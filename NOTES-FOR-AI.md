# BalatroRunArchive — 结构说明（给改代码的 AI 或人）

现行结构见 [架构说明](docs/architecture.md)。下文记录旧版单文件实现和原版采集的历史背景。

本文件面向要接手改这个 mod 的对象。读完应该能定位到任何一个采集点，并且知道哪些地方踩过坑。

## 2026-12 合并 Battle Records 显示

- 牌面、牌组和牌型等级由 `preview_card.lua`、`joker_view.lua`、`deck_view.lua`、`hand_view.lua` 负责；它们在 `lovely.toml` 中注册为独立模块，由 `run_archive.lua` 的适配层从 Recorder API 转换数据后调用。
- 详情页统一通过 `show_archive` 原地替换内部 UIBox，只有第一次打开会触发原版 `overlay_menu` 动画。
- 「最终状态」三个段用 `RunArchive.final_expanded` 做手风琴，同一时间只展开一段。
- 「未操作盲注的重开计入弃局」开关保存在 `%APPDATA%\Balatro\run-archive-settings.txt`，默认关闭；未操作重开由 Recorder 的 `unplayed` 字段提供，旧记录按盲注节点数量推断。
- 依赖 Recorder 1.1.0：开局/盲注快照、重开分类、牌型等级中的 chips、mult、visible 字段。
- 显示层代码来自 Battle Records 的合并，许可证同为 GPL-3.0。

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
| `lovely.toml` | 注册归档模块，在游戏初始化后加载 |
| `main.lua` | Steamodded 环境的入口，复用 Lovely 注册的同一模块 |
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
| `G.FUNCS.use_card` | 按钮回调 | `redeem` / `gain` / `use`（包内「直接用」记 `gain` + `use` 两行） |
| `G.FUNCS.skip_booster` | 按钮回调 | `skip` |
| `G.FUNCS.skip_blind` | 按钮回调 | 跳过盲注 → 建 `skipped = true` 节点（含 `tag`） |
| `G.FUNCS.buy_from_shop` | 按钮回调 | `buy` |
| `G.FUNCS.sell_card` | 按钮回调 | `sell` |
| `create_card` | 全局函数 | 塔罗生成物 → `gain`；tag 送小丑（`top` / `rta` / `uta`）→ `gain`（独立行） |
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
| 真实 24 注局（ante 8） | ~1,100 | ~1.7% | 230 KB |
| 满配 Ante 39，无手牌记录 | 1,283 | 2.0% | 441 KB |
| 满配 Ante 39，每注 7 手（819 手） | 2,445 | 3.7% | 427 KB |
| 满配 Ante 39，每注 20 手（2,340 手） | 5,487 | 8.4% | 892 KB |

常量表按**值**去重：`card_state` 里的字段名（`save_fields`、`nominal`、`sprite_facing` …）
整份文件只占一个槽，第 N 张牌只贡献它独有的值。所以"牌变多"不等于"常量变多"。
余量至少 12 倍（极端每注 20 手），无尽打到 ante 39 也碰不到顶。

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

### 每手牌：采集、得分与紧凑存储

`node.hand_plays` 是**每一手**的记录，和 `node.hands`（每注的牌型汇总）是两套东西。挂在
`G.FUNCS.play_cards_from_highlighted` / `discard_cards_from_highlighted`，采样必须在原函数**之前**
——两个 handler 都会重排并消耗 `G.hand.highlighted`。

得分不用差分：`check_and_set_high_score('hand', hand_chips*mult)` 每打一手调一次（`state_events.lua:1033`），
现有的那个 hook 顺手把分数回填到「本盲注最近一条没有 chips 的 play」上。弃牌没有分数。
一注内结算是阻塞的，所以配对不会串。

**牌面必须用紧凑格式**。`highlighted_cards()` 只存 `rank / suit / enhancement / edition / seal`。
如果图省事直接调 `card_data()`（22 字段的 `card_state`，约 1.9 KB/张），实测 Ante 39 每注 7 手
会涨到 **8.5 MB / 18,824 常量（28.7%）**，每注 20 手更是 **24 MB / 52,286 常量（79.8%）**——
那才真的需要按盲注拆文件。紧凑格式下同样场景是 **427 KB / 2,445 常量（3.7%）**，
每注 20 手也只有 892 KB / 5,487 常量。所以拆文件依然不需要。

软保险丝：`SHOP_ITEM_WARN = 200`（单注商店动作）、`FILE_SIZE_WARN = 2 MB`（单局文件）。
只打印一次报告，不丢数据、不截断。正常局（每注 4–7 手、<30 次商店动作）不会触发。
触发了就说明有 mod 在异常地产生数据，先看日志再决定要不要改布局。

**展示分三级**：列表 → 盲注页 → 「查看每手」页。盲注页的「对局内」只放前 3 行纯文本预览
和一个小链接，超过 3 手才出现；完整列表在 `hand_list_page()`，每行下面列出紧凑牌面。
**不要把手牌行做成宽 `simple_button`**——试过 `minw = 11.4`，会把整个 overlay 撑开，
标题和商店列被挤出屏幕。窄按钮（1.8）或 `row_text` 才行。

两个本次测试抓出来的坑：

1. boss 名不能只看 `G.GAME.blind.config.blind`——盲注刚开始时 1-3 的 boss 还没挂上，
   显示成光秃秃的「1-3」。优先读 `G.GAME.round_resets.blind`（选盲注界面选定的那个对象），
   `capture_node()` 再兜底一次。
2. 消耗品可以在**对局中**用（教皇、皇后都试过），不能全归到商店。每条 item 带 `phase`
   （用 `G.STATE == G.STATES.SHOP` 判断）；塔罗生成的 `gain` 延迟 0.4 秒回来，状态可能已经
   变了，所以继承它那条 `use` 的 phase。旧数据没有 phase，仍归商店。

网格按 `(ante, slot)` 建索引而不是数组下标：跳过的盲注也会建一个 `skipped = true` 节点
（`begin_skipped_blind()`，在 `skip_blind` 原函数之前建，因为原函数会立刻翻 `blind_on_deck`
并触发 tag），格子上写「· 跳过」，点进去是 tag 和它送出的包/小丑。真正没记录到的才留透明
占位，1-3 始终在第三格，2-1 不会顶到 1-1 的位置。每页 8 个 ante = 24 格。

单个盲注的详情页（`node_detail_page`）按整页分页：`NODE_DETAIL_PAGE_ROWS = 14`，标题、统计、
「对局内」「商店内」两个段落和结束行全部算进行数，切完页再追加底部翻页器。原先按段分页
（每段 8 条）没有把固定行算进去，一页里两个翻页器各翻各的，内容多了照样超出屏幕；现在只剩
一套，段内分页已去掉（`append_item_lines` 只负责渲染）。`RunArchive.node_detail_page` 在进入
节点和从节点返回时归 1。

历史卡牌（最终状态页）一律强制 `card.facing = "front"` 和 `card.sprite_facing = "front"`：
存档里的 `facing` 可能是 `"back"`（快照时在商店货架或未翻开的包上），而 `Card:hover()` 只对
`facing == "front"` 的卡生成 tooltip，漏掉 `facing` 就会出现「卡面是正面、悬停没有介绍」。

### 读失败时的行为（不要破坏）

`read_lua()` 返回 nil 时，`load_run_detail()` 回退到 index 里的摘要：详情页显示空，游戏不崩。
任何格式改动都要保住这条——单个坏文件不能连带把账本搞崩。

### 已知未修：inf / nan

无尽 ante 30 往后，`chips` 和 `best_hand_score` 会溢出 double 变成 `inf`。
`encode_value` 里 nan 被写成 `"0"`（有意，避免污染 `math.max` 的统计），但 inf 会落到
`string.format("%.14g", inf)` 写成字符串 `inf`——它在 Lua 里只是一个未定义的全局变量，
读回来是 **nil**：那一注得分显示 `-`，最高分统计掉到 0。不崩，静默丢值，常规对局到不了这个量级。
真要修：inf 写 `(1/0)`、-inf 写 `(-1/0)`，读回来还是 inf。

### 存档按存档位分目录

`G.SETTINGS.profile` 是 1 / 2 / 3，账本放在 `comfort-run-history/p<slot>/`，`data_dir()` /
`index_file()` / `runs_dir()` 都从这里取。`archive_cache` 记住当前 slot，切档时清空并重置
`RunArchive.current / detail_id / node_id / list_page`，否则会把上一档的对局带过来。老版本
把数据写在 `comfort-run-history/` 根下，升级后需要搬到 `p<slot>/`。

### 钩子包装必须原样转发参数

`G.FUNCS.discard_cards_from_highlighted` 的原版签名是 `(e, hook)`。`hook = true` 表示这是
The Hook boss 的强制弃牌，原版会跳过 `ease_discard(-1)` 和 `G.STATE = DRAW_TO_HAND`。只写
`function(e)` 并把 `hook` 丢掉，会让强制弃牌扣玩家的弃牌次数、把状态机切到 DRAW_TO_HAND，
出牌结算走不完，表现为「分数够了但过不去、卡组上移、没有结算动画」。
`dev-tools/hook_signature_check.py` 会扫出这类丢参。

### 分页与筛选

盲注详情页按整页 14 行分页（`NODE_DETAIL_PAGE_ROWS`），段内不再单独翻页。对局列表页有
首页 / 末页 / 跳转；跳转是 10 个页码一行的网格（`page_jump_rows`），展开时列表隐藏。筛选
（结果 / 卡组 / 难度 / 排序）改成点击展开 2 列选项（`RunArchive.filter_open`），不再是点击
循环。

### 胜利判定不能用 G.GAME.won

原版 `state_events.lua:96-118`：先按 `chips >= blind.chips` 算 `game_over`，但在进入这个分支
之前就把 `G.GAME.won = true` 了，条件只看 `ante >= win_ante and blind_on_deck == 'Boss'`。
所以**打输第 8 注 Boss 时 won 也是 true**，`win_game()` 只在 else（真过关）分支调用。
账本因此改为 hook 原版 `win_game()` 记胜利，`create_UIBox_win` 作为第二道网（`mark_win`
幂等）；`endless_reached` 也只看 `ante > win_ante`，不再读 won。老记录不迁移。

### 盲注开场的小丑阵容

每个节点存 `jokers = { key, ... }`（`joker_keys()`，只在 `begin_blind` /
`begin_skipped_blind` 写，不新增钩子）。目的是让「某张小丑待了几注」靠观察而不是配对
buy/sell：被销毁、被吃、变形的卡下一注自然消失。空阵容不落字段；旧记录没有这个键，读的时候
要判空。同一商店内买了又卖掉的不会出现在任何快照里。

### 抬头统计的不变式

`compute_stats` 里既非胜也非负的结果都进 `stats.unknown`（放弃、进行中、旧数据），所以
`total = wins + losses + unknown`。抬头就是按这个顺序排的五行；最高连胜在「统计」页，
不在抬头。

### 种子复制

原版 `G.FUNCS.copy_seed` 只复制 `G.GAME.pseudorandom.seed`（当前局），历史记录得自己写：
`G.FUNCS.runarchive_copy_seed` 读 `find_run(detail_id).seed`，走
`love.system.setClipboardText`，保留 `G.F_LOCAL_CLIPBOARD` 兜底；按钮文案用
`RunArchive.seed_copied_id` 切换成「已复制」。

### 胜利捕获按记录 id 记账

`win_saved` 曾是布尔，只在 `create_new_run_record` 里清零。`Game:start_run` 的 savetext 分支
（Continue）复用读档里的旧记录，不调用它，于是上一局的胜利标记留到下一局，`mark_win` 第一行
就 return —— 第 60 局过了 8-3、原版连胜也在涨，账本却记成未知。现在改成 `win_saved_id`：
`mark_win` 和底注 9 保底都按当前记录 id 判重，`Game:start_run` 的所有分支都会清零。捕获成功时
打一行 `[BalatroRunArchive] win captured id=`，便于和 `[WinProbe][win_game]` 对照。
**待验证**：该解释与数据吻合（58/59/61 都 win，只有 60 漏），但没有直接证据证明第 60 局走了
savetext 分支；测试 mod 的 win_probe.lua 就是为了下一次能确认。

### 弃局回填最终字段

`abandon_open_runs` 原来只改 status/result/时间，`final_*` 还留着开局时的 1 / 0 / nil，概览看起来
像只打了一注。现在 `furthest_node()` 取最高底注的节点（控制台乱跳时列表顺序不可靠），
`backfill_final_from_nodes()` 填 final_ante、final_round = (ante-1)*3+slot、盲注、金钱、剩余手牌，
并把摘要同步回 index。只对当时仍 in_progress 的局生效；旧记录不会自动重算。

### 两种胜率并列

`compute_stats` 对每个卡组也计 `unknown`；`rate_of(wins, games)` 算两套：只算打完的
（`stats.win_rate` / `row.rate`）和未知按输算（`win_rate_all` / `rate_all`），显示成
`97.7% (42/43) / 91.3% (42/46)`。`total = wins + losses + unknown` 仍然成立。
没有打完任何一局的卡组不列进按卡组表。

### 进行中的局不进统计

`compute_stats` 先过滤 `status/result == in_progress`，用剩下的算 total、胜负、未知和按卡组。
「未知」只含 `abandoned`——这是「开了新局、上一局没结果」的那一类。这样抬头不会再比档案里
打完的局多出一条，也不会把「正在打」和「放弃」混成一个数。列表仍照常显示进行中的那一局。

### 牌型等级页与超新星

`snapshot_final_state` 存 `hand_levels = { {key, level, played, order} }`，按等级降序、牌型大小
升序。详情页第四个页签按这张表渲染，每行是 `等级 N · 使用 M`。`played` 就是超新星 tooltip 读的
`G.GAME.hands[*].played`，所以这张表同时充当超新星的结局数值，不需要额外字段。
旧记录没有 `hand_levels` 时会显示「无」，不回填。

### 读全局的小丑值：占卜师

占卜师的 tooltip 读 `G.GAME.consumeable_usage_total.tarot`，超新星读 `G.GAME.hands[*].played`——
两者都不在卡上，档案重建的卡悬停时只会拿到当前局的数（或 0）。可捕获的只有这两个全局：
快照里存 `tarot_used_total` 与 `fortune_teller_extra`，概览页据此显示
「占卜师 +N 倍率 · 塔罗 M 张」。旧记录回退为：数节点里 `use` + `set=Tarot` 的行，
倍率读 `card_state.ability.extra`。**tooltip 本身无法按历史记录显示**，除非改原版函数。
