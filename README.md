# Balatro Run Archive

对局历史是 Balatro 的局后复盘界面。它通过独立记录器读取当前档位的档案，展示胜负、连胜、卡组统计、每个盲注的出牌和商店明细。可打开过去一局并复制种子，也可以把档案导出为 JSON 或 CSV。

## 安装与使用

1. 安装 Lovely。Windows 上把 `version.dll` 放入 `Balatro.exe` 所在目录。已在 Lovely 0.10.0 下测试，Steamodded 可选。[Lovely 下载](https://github.com/ethangreen-dev/lovely-injector/releases)
2. 安装 Balatro Archive Recorder **1.0.1 或以上**和对局历史。解压后，把各自的模组文件夹放入 `%APPDATA%\Balatro\Mods`，确保每个文件夹内能直接找到 `lovely.toml`。[记录器](https://github.com/haotiangod/BalatroArchiveRecorder) · [对局历史下载](https://github.com/haotiangod/BalatroRunArchive/releases/latest)
3. 重启游戏，在选项菜单选择「对局历史」。

想一次装齐，可从发布页下载 `BalatroArchiveSuite-2.0.0.zip`，包内有三个模组。账本也可按需单独安装。升级时把新文件复制到同名模组目录即可，已有档案可以继续读取。[整合包](https://github.com/haotiangod/BalatroRunArchive/releases/latest) · [账本浏览器](https://github.com/haotiangod/BalatroArchiveBrowser)

如果同时启用了 Balatro Comfort Pack，确认其内置历史模块显示为 `external`，由独立记录器负责写入。

## 商店和卡包

在对局详情的「按底注」页打开某个盲注，向后翻页可查看该盲注之后的初始报价、重掷报价和打开的卡包候选。旧对局继续显示原有的购买和使用记录。账本的购买统计沿用原来的行为口径。

## 数据存在哪

```
%APPDATA%\Balatro\comfort-run-history\
    p1\              存档位 1
    p2\              存档位 2
    p3\              存档位 3
        index.data       对局摘要
        runs\1\report.data   单局概览及盲注目录
        runs\1\blinds\       按局内序号存放盲注明细
```

P1 / P2 / P3 各自保存记录。新版直接读取数据文件，可读旧版 `index.lua` 和 `runs/N.lua`。正常升级无需批量转换。盲注标签可重复，局内序号区分每次出现的位置。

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

点「卡组」或「难度」可在三列列表中按牌背或筹码和名称筛选。每页最多显示 15 项，再次打开会定位到已选项所在页。点「全部」清除这一项筛选。购买页每页展示 12 项，包含卡面、名称与次数。缺少对应模组时按档案中的名称显示。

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
| 失败 | 盲注失败并结束游戏 |
| 未知 | 开了下一局、上一局没结果。会中断连胜，但不计入胜负场次。这类局的信息从打得最远的那个盲注回填，不会停在开局时的底注 1 / 回合 0。**正在进行的那一局不算未知，也不进任何统计** |

## 常见问题

- **旧对局的盲注明细为什么较少？** 详情会显示档案里已有的数据。较早版本写入的档案可能只有购买和使用记录。
- **为什么有一局显示「未知」？** 开始新局后，上一局若没有结算结果会显示为未知。它会中断连胜。进行中的对局仍显示在列表里，结算前不计入胜率。
- **为什么有时最后一家商店的汇总为零？** 商店交易明细逐笔记录，开包、重掷与购买的汇总在进入下个盲注时结算。
- **遇到缺记录或启动问题？** 请提供游戏、Lovely、记录器与历史界面的版本、复现步骤和相关日志。Windows 上的 Lovely 日志位于 `%APPDATA%\Balatro\Mods\lovely\log`。[提交 Issue](https://github.com/haotiangod/BalatroRunArchive/issues)

## 开发与许可

对局历史界面由 tinycat 从 ZhiSunian 的 Balatro Comfort Pack 对局历史模块移植。当前 UI 在 `BalatroRunArchive/run_archive.lua`，采集与写盘由记录器维护，账本界面在自己的仓库维护。[原始项目](https://github.com/kekeasure/balatro-custom-mods) · [架构说明](docs/architecture.md)

本项目采用 GPL-3.0，完整源码随安装包提供。[完整许可证](LICENSE)
