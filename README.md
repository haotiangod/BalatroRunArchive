# Balatro Run Archive

对局历史记录 mod。一局一个文件，记录每注的得分、金币、牌型和商店消费。

## 需要先装这两个

### 1. Lovely（注入器）

没有它任何 mod 都加载不了。

1. 打开 <https://github.com/ethangreen-dev/lovely-injector/releases>
2. 下最新的 `lovely-x86_64-pc-windows-msvc.zip`
3. 解压，把里面的 `version.dll` 复制到游戏根目录

游戏根目录 = 和 `Balatro.exe` 同一个文件夹，一般是
`C:\Program Files (x86)\Steam\steamapps\common\Balatro\`

4. 启动一次游戏再退出。检查 `%APPDATA%\Balatro\Mods\lovely\` 有没有生成 `config.toml`，有就说明注入成功。

### 2. Steamodded（mod 框架）

1. 打开 <https://github.com/Steamodded/smods/releases>
2. 下最新的 `smods.zip`
3. 解压，把整个 `Steamodded` 文件夹放进 `%APPDATA%\Balatro\Mods\`

最终路径应该是 `%APPDATA%\Balatro\Mods\Steamodded\manifest.json` 这样。

4. 启动游戏，主菜单点「Mods」，列表里有 Steamodded 就对了。

> `%APPDATA%` 怎么打开：按 `Win + R`，输入 `%APPDATA%` 回车，进 `Balatro` 文件夹。

## 装本体

1. 解压 `BalatroRunArchive` 文件夹（不要解开里面的文件）到 `%APPDATA%\Balatro\Mods\`
2. 如果装了 **Balatro Comfort Pack**，一般不用动：Comfort Pack 检测到独立版 `BalatroRunArchive` 已安装时，会自动停用它自带的 `run_history`（`main.lua` 里的 `standalone_mod_available`，状态显示为 `external`），两边不会各记一份。只有发现 `comfort-run-history` 里出现重复对局时，才需要打开 `%APPDATA%\Balatro\Mods\BalatroComfortPack\config.lua`，把这一行改成 `false`：

   ```lua
   run_history = false,
   ```

   没装 Comfort Pack 就跳过。

3. 完全退出游戏再启动

## 确认装好了

主菜单 →「Mods」→ 列表里有 `Balatro Run Archive`。
打开账本 →「历史战绩」→ 能看到打完的对局。

## 数据存在哪

```
%APPDATA%\Balatro\comfort-run-history\
    p1\              存档位 1
    p2\              存档位 2
    p3\              存档位 3
        index.lua    这个档全部对局的摘要
        runs\1.lua   这一局完整数据
        runs\2.lua
```

账本跟着游戏里的存档位走：P1 / P2 / P3 各记各的，切到哪个档就只显示那个档的记录。都是文本文件，可以直接打开看。删掉某个 `runs\N.lua` 不会让游戏崩溃，那一局只是点不进详情。

## 导出成 JSON / CSV（做统计用）

`tools\lua2json.py` 把这些 Lua 文件转成通用格式，不需要装 Lua。数据现在按存档位分目录，导出时指到具体那一档：

```
python tools/lua2json.py "%APPDATA%\Balatro\comfort-run-history\p2" "D:\out"
```

输出到指定目录：

| 文件 | 内容 |
|---|---|
| `runs.json` | 每局完整数据，卡牌、事件、节点都在 |
| `runs.csv` | 每局一行：结果、牌组、赌注、幕数、最高手牌、用时 |
| `nodes.csv` | 每个盲注一行：得分、金币、剩余手牌、牌型、商店买卖 |

也能指定路径：

```
python tools\lua2json.py "D:\my-save\comfort-run-history" "D:\out"
```

CSV 用 UTF-8 带 BOM，Excel 直接双击打开不会乱码。

## 界面

历史战绩顶部一行：总对局 / 胜 / 负 / 连胜 / 未知。「未知」只算开了下一局、上一局没有结果的记录；正在进行的那一局不进任何统计，所以总对局 = 胜 + 负 + 未知。最高连胜在「统计」页。「统计」页的胜率同时给两个数：`97.7% (42/43)` 只算打完的局，`91.3% (42/46)` 把未知按输算，两个都保留。

历史战绩 →「详情」，四个页签：

| 页签 | 内容 |
|---|---|
| 概览 | 结果、牌组、赌注、种子（旁边有「复制」按钮，直接复制这一局的种子）、幕数、最高手牌；这一局持有占卜师时，还会多一行「占卜师 +N 倍率 · 塔罗 M 张」 |
| 按底注 | 一排三个按钮（1-1 / 1-2 / 1-3），点进去看那一注 |
| 最终状态 | 小丑、牌组、优惠券 |
| 牌型等级 | 每个牌型的最终等级，以及这一局打出过多少次 |

「按底注」点进单个盲注后：

```
1-2  大盲注
本注得分        960
金钱            $4
剩余手牌 / 弃牌  4 / 1
牌型            同花顺 x1
商店            卡包 2
    购买        暴食小丑
    使用        小丑包          → 获得 绿色小丑
    跳过
结束            2026-12-01 14:21
```

## 结果怎么算

| 结果 | 什么时候写 |
|---|---|
| 胜利 | 打完第 8 注 Boss 的瞬间，不管之后是否继续无尽。主判定用原版 `win_game()`；进入底注 9 也会补记一次，覆盖那些跳过了胜利画面的路径。进入 8-3 但没打过不算 |
| 失败 | 血耗尽 |
| 未知 | 开了下一局、上一局没结果。会中断连胜，但不计入胜负场次。这类局的信息从打得最远的那个盲注回填，不会停在开局时的底注 1 / 回合 0。**正在进行的那一局不算未知，也不进任何统计** |

## 已知问题

- **单盲注详情页分两段**：「对局内」先列前 3 手的牌型和得分，「商店内」列买卖和获得；只要这一注打过牌，就出现「查看每手」，进入独立页面看每一手的具体扑克（花色 + 点数），每页 8 条。盲注详情页本身按 14 行一页翻页，段里的动作跟着整页走
- **异常才打印的保险丝**：某个盲注的商店动作超过 200 条、或单局文件超过 2 MB 时，在日志里报一次；不丢数据、不截断，正常情况下不会看到
- **最后一注后面的商店只记明细**：买了什么、用了什么会记下来，但「开包数 / 重掷数 / 购买数」这几个汇总要等下一个盲注开始才算，所以最后一家的这三个数字是 0
- **卡包名是写死的中文**：游戏本体没给卡包做本地化，15 个名字硬编码在 `run_archive.lua` 里
- **塔罗生成物只追这几种**：审判、灵魂、皇帝、女祭司、愚者用掉之后生成的东西，会记在「使用」那一行后面。女皇不加进来是因为它不生成卡（只给两张牌加 Mult），其余塔罗的牌面转换也不追
- **跳过盲注也有格子**：跳过后会建一个「· 跳过」节点，点进去是获得的标签和标签送出的包/小丑；标签送钱、送优惠券不单独记
- **包内直接用掉会记两行**：在包里对一张塔罗/星球点「使用」（不是「选择」）时，先记「使用 包 → 获得 xx」，再记「使用 xx → 获得 …」，这样能看出这张牌是从哪个包来的
- **每个盲注都存一份开场阵容**：节点里的 `jokers` 字段是这一注开始时的小丑 key 列表，只在存档里，界面不显示。用它算「某张小丑待了几注」不需要配对买卖，被销毁、被吃、变形的卡下一注自然消失；同一家商店里买了又立刻卖掉的不会出现在任何快照里，只能从买卖行看出来

## 许可证

本项目按 **GPL-3.0** 分发，完整许可证见包内的 `LICENSE`。

`run_archive.lua` 来自 **Balatro Comfort Pack**（原作者 ZhiSunian，仓库
<https://github.com/kekeasure/balatro-custom-mods>），该 mod 使用 GPL-3.0。

本版对原 `BalatroComfortPack/modules/run_history.lua` 做了这些修改：

- 对局数据从 `profile.jkr` 改存到 `comfort-run-history\` 下，一局一个文件
- 新增按盲注节点的数据采集（得分、金币、剩余手牌、牌型、商店消费）
- 详情页加了「按底注」页签
- 其余逻辑未改动

按 GPL-3.0 要求，完整源代码随包提供，就是 `BalatroRunArchive\run_archive.lua`，未做任何混淆或剥离。

技术实现细节见同目录的 `NOTES-FOR-AI.md`。
