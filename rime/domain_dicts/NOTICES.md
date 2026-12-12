# 词库来源与许可声明（THIRD-PARTY NOTICES）

本目录下的领域词库，优先取自**长期维护的开源/开放词库**。逐项列明出处、版本、许可与处理方式。

生成方式见 `tools/fetch_oss_data.mjs`（下载原始数据）与 `tools/make_oss_dicts.py`、
`tools/make_lol_sources.py`（转成 Rime 词表）。原始数据留档在 `data/` 下。

---

## 1. THUOCL — 清华大学开放中文词库

| 项 | 内容 |
|---|---|
| 项目 | THUOCL（THU Open Chinese Lexicon），清华大学自然语言处理与社会人文计算实验室 |
| 地址 | <https://github.com/thunlp/THUOCL> |
| 许可 | **MIT License, Copyright (c) 2018 THUNLP**（原文见本目录 `licenses/THUOCL-MIT.txt`） |
| 版本 | 仓库 master 分支，2026-12-11 取用 |
| 引用要求 | 韩世依, 张钰晖, 马云山, 涂存超, 郭志芃, 刘知远, 孙茂松. THUOCL：清华大学开放中文词库. 2016. |

**用到哪些类别**：`IT`、`medical`、`caijing`、`law`（其余 animal/car/chengyu/diming/food/lishimingren/poem 也已下载留档，未挂载）。

**处理方式**（`tools/make_oss_dicts.py`）：

1. 剔除与雾凇主词库重复的词（THUOCL 里绝大多数词主词库已有）；
2. 剔除中英混排（`jar包`、`Java代码`）与含主字表外生僻字的词（`读律佩觽`）—— 这类词 Rime 无法自动注音；
3. 词频用 sqrt 压缩到 200–1000，避免 THUOCL 的网页标签频次（可到 60 万）压过常用词。

**产出**：`it` 89 条、`medical` 267 条、`finance` 175 条、`law` 396 条新增词（已与 `sources/*.txt` 中的人工补充合并）。

---

## 2. web_slang — 网络流行语词表

| 项 | 内容 |
|---|---|
| 直接来源 | <https://github.com/mizorewww/rime-qwen-freq> 的 `web_slang.dict.yaml`（release v0.2.0） |
| 该仓库许可 | **MIT License, Copyright (c) 2026 mizorewww** |
| 该词表上游 | <https://github.com/felixonmars/fcitx5-pinyin-zhwiki>（**Unlicense**）+ <https://github.com/outloudvi/mw2fcitx> |
| 数据源头 | 中文维基百科 → 受 **CC BY-SA 4.0** 约束（Wikimedia 条款） |
| 词表自述 | `# 网络流行语 fcitx5-pinyin-zhwiki 0.3.1 (20261018)` |
| 产出 | `net_slang` 423 条（带拼音，直接沿用上游读音） |

> ⚠️ 该词库因为是维基百科的衍生作品，**随 CC BY-SA 4.0 分发**：`domain_dicts/net_slang.dict.yaml`
> 及 `sources/web_slang.txt` 按 CC BY-SA 4.0 授权，转载时需保留本声明。

---

## 3. ai-glossary-mandarin — 人工智能术语（中英对照）

| 项 | 内容 |
|---|---|
| 地址 | <https://github.com/eugenesiow/ai-glossary-mandarin> |
| 许可 | **CC BY-SA 4.0**（原文见本目录 `licenses/ai-glossary-CC-BY-SA-4.0.txt`） |
| 内容 | README 中的 `paperswithcode` 任务名—中文对照表 |
| 处理 | 抽取中文列 → 只保留纯汉字 2–10 字 → 与主词库去重 → 权重 550 |
| 产出 | 431 条，与人工补充合并为 `ai` 共 529 条 |

> 同样按 **CC BY-SA 4.0** 随附分发。

---

## 4. Riot Data Dragon — 英雄联盟

| 项 | 内容 |
|---|---|
| 地址 | <https://ddragon.leagueoflegends.com/>（版本 **16.24.1**） |
| 内容 | 173 位英雄的中文名/称号/英文名、863 件装备名 |
| 许可 | **不是开源许可**：Riot 官方公开数据，受 Riot Games 法律声明（Legal Jibber Jabber）约束，仅用于个人输入法便利，不得用于商业再分发 |
| 处理 | 剔除含 HTML 标记/空格/下划线的装备名 21 条；英文名编码去标点（`Dr. Mundo` → `drmundo`） |
| 产出 | `lol` 407 / `lol_items` 515 / `lol_en` 199 |

原始 JSON 留档：`data/lol/champion_zh.json`、`champion_en.json`、`item_zh.json`。

---

## 5. 人工整理（无对应开源词库可用）

以下领域在 2026-12-11 的检索中**没有找到长期维护、许可清晰的开源中文词库**
（维基百科正文接口在本机网络不可达；术语在线、CNKI 等不开放再分发），
因此保留人工整理，并已与主词库、THUOCL 去重：

| 词库 | 条数 | 说明 |
|---|---|---|
| `se` | 103 | 软件工程过程/架构/质量；THUOCL_IT 主要覆盖具体技术，未覆盖管理过程术语 |
| `telecom` | 97 | 通信：天线/射频/光传输/网络切片等 |
| `mech` | 147 | 机械设计：公差配合/轴承/丝杠/热处理等 |
| `arc_raiders` + `arc_raiders_en` | 109 + 50 | 《弧光猎人》(ARC Raiders) 国服官方定名与玩法术语，英文取 Embark 官方用词 |

这三个领域如需彻底开源化，建议的候选上游是「全国科学技术名词审定委员会·术语在线」
与 GB/T 标准术语库——但都需要单独取得授权，不适合直接再分发。

---

## 6. 基础词库（非本目录，但同样是开源词库）

| 项 | 内容 |
|---|---|
| 项目 | 雾凇拼音 rime-ice |
| 地址 | <https://github.com/iDvel/rime-ice> |
| 许可 | **GPL-3.0** |
| 说明 | 主词库 187 万源词条（去重后编译 98 万）；本目录的领域词表在挂载顺序上排在其后，同码时主词库优先 |

---

## 附：许可文件

- `licenses/THUOCL-MIT.txt`
- `licenses/ai-glossary-CC-BY-SA-4.0.txt`
- `licenses/rime-qwen-freq-MIT.txt`
- `licenses/fcitx5-pinyin-zhwiki-Unlicense.txt`
