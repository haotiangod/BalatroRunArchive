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

原始 1962 行，现约 2280 行。**只改了存储层、采集层、展示层**，UI 框架、卡牌渲染、筛选排序全部沿用原实现。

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
| `Game:update` | 方法 | `check_win_checkpoint()` |
| `create_UIBox_win` | 全局函数 | 兜底 `finalize_run("win")` |
| `Game:update_game_over` | 方法 | `finalize_run("loss" / "endless_loss")` |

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
final_jokers / final_deck / vouchers / events = {{kind, card, ante, round, blind_key, at}}
```

`result` 取值：`win` / `loss` / `endless_loss` / `abandoned` / `in_progress`。
`abandoned` 是「结果未知」：不计胜负，但 `compute_stats()` 里会让 `current_streak` 归零。

## 展示层

`create_UIBox_run_archive_detail()` 三个 tab：`overview` / `nodes` / `final`。

`RunArchive.detail_tab` 控制 tab；`RunArchive.node_id` 控制「按底注」是否钻进单节点页（非 nil 时 `detail_nodes` 返回 `node_detail_page()`，否则返回 3 列按钮网格）。切 tab 和换局都要把 `node_id` 置 nil。

`detail_tab_button` 的宽度是 1.45（三个并排），容器 `minw = 13.2`。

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
