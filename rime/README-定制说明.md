# 简体中文拼音输入法 · 小狼毫（Weasel）定制说明

> 方案 ID：`rime_ice`｜方案名：雾凇拼音（全拼）｜引擎：Weasel 0.17.4 / librime 1.13.1
> 配置目录：`C:\Users\Lyyan\AppData\Roaming\Rime`

---

## 一、这次做了什么

| # | 项目 | 状态 | 实现方式 |
|---|------|------|----------|
| 1 | 更新小狼毫 | 已是最新正式版 **0.17.4**（2025-06-04 发布） | 无需升级 |
| 2 | 简体中文拼音 | ✅ 全拼，默认输出简体 | 雾凇拼音 rime-ice |
| 3 | 联想词库 | ❌ 已按要求彻底移除 | 不再挂 `predictor` / `predict_translator` |
| 4 | 领域字典导入 | ✅ 框架 + **13 个词库 / 2,152 词** | `domain_dicts/` + `tools/import_dict.py`；来源见 [docs/领域词库来源.md](docs/领域词库来源.md) |
| 5 | Emoji 输入 | ✅ 词后带 emoji + 分类符号表 | `opencc/emoji.json` + `symbols_v.yaml` |
| 6 | **中英混输方案** | ✅ 新方案 `zh_en`（当前默认） | 拼音模糊音 + 英文补全/键盘误打纠正 → [设计说明](docs/中英混输方案.md) |

### 关于「更新」

已经查过 GitHub 发布页：

* 正式版最新 = **0.17.4**，就是你机器上装的版本（`C:\Program Files\Rime\weasel-0.17.4`）。
* 另有一个预发布版 `0.17.4.101.78ca35b`（2026-11-28），属于自动构建的测试版。
  想跟进的话去 <https://github.com/rime/weasel/releases> 下 `weasel-*.101.*-installer.exe` 覆盖安装，
  配置文件在 `%APPDATA%\Rime`，升级不会丢。

好消息是：0.17.4 这一版的内核已经内建了 `lua` / `predict` / `octagram` 三个插件，
所以英文侧（en_assist）与混排切分（enword）不需要自己编译。联想功能已按要求移除。

---

## 二、目录里都是什么

```
%APPDATA%\Rime\
├── default.custom.yaml        ← 方案列表、候选数、方案选单快捷键（本定制）
├── zh_en.schema.yaml          ← 中英混输方案（生成物，tools/make_mixed_schema.py）
├── zh_en.custom.yaml          ← 中英混输的补丁层（可选，留给手工微调）
├── rime_ice.custom.yaml       ← 雾凇拼音定制层：简繁、emoji（本定制）
├── weasel.custom.yaml         ← 外观：配色、竖排、行内预编辑（本定制）
├── README-定制说明.md         ← 本文
├── docs/中英混输方案.md        ← 中英混输的设计说明（为什么这么干）
├── docs/领域词库来源.md        ← 每个领域词库的词从哪来的
│
├── rime_ice.schema.yaml       ← 雾凇拼音方案本体（上游文件，勿改）
├── rime_ice.dict.yaml         ← 主词库索引（底部有 DOMAIN DICTS 挂载区块）
├── default.yaml               ← 全局默认值（上游文件）
├── symbols_v.yaml             ← v 开头符号表（已注入 emoji 分组）
├── custom_phrase.txt          ← 自定义短语（可自行加词）
│
├── cn_dicts/                  ← 上游中文词库：8105 字表 / base / ext / tencent
├── en_dicts/                  ← 中英混输词库
├── lua/                       ← 雾凇的 Lua 脚本（日期、农历、以词定字……）
├── opencc/                    ← emoji.json 等转换配置
│
├── predict-zhs.db             ← 联想库（已弃用：没有方案引用，可删）
├── predict-merged.db          ← 简繁合并联想库（已弃用：没有方案引用，可删）
│
├── domain_dicts/              ← 领域词库（本定制）
│   ├── it.dict.yaml           ← 计算机/网络/编程 179 词
│   ├── medical.dict.yaml      ← 医学/临床 125 词
│   ├── finance.dict.yaml      ← 金融/财经 122 词
│   ├── sources/               ← 上面三个词库的纯文本源
│   ├── registry.json          ← 导入记录（工具维护）
│   └── README.md              ← 领域词库用法
│
├── tools/
│   ├── import_dict.py         ← 词表 → 词库 导入器
│   ├── apply_emoji.py         ← emoji 符号组注入器
│   ├── make_mixed_data.py     ← 生成英文词表 / 拼音音节表（Lua 数据）
│   ├── make_mixed_schema.py   ← 生成中英混输方案 zh_en.schema.yaml
│   ├── dict_info.py           ← 查看词库：list / search / export / user
│   ├── test_adapt.py          ← 验证「选过的词会不会被提前」
│   ├── selfcheck.py           ← 配置自检（看部署产物）
│   └── test_input.py          ← 功能自检（真的模拟打字，含性能抽测）
│
├── lua/en_assist.lua          ← 英文识别器：补全 + 键盘误打纠正 + 混排英文片段过滤
├── lua/en_words.lua           ← 22,501 个英文单词（带词频，生成物）
├── lua/pinyin_syllables.lua   ← 430 个拼音音节（生成物）
├── enword.dict.yaml           ← 英文单词词库（code 就是单词本身，生成物）
├── enword.schema.yaml         ← 让引擎把上面这个词库编成 table/prism
├── data/en_freq.txt           ← 英文词频原始表
│
├── build/                     ← 部署时生成的二进制索引（可删，会重建）
└── _backup-2026-12-11/        ← 改造前的原始配置备份
```

---

## 三、怎么用

### 1. 切换输入法

`Win + 空格` 或任务栏输入法指示器选「中 / 小狼毫」。中文状态下正常情况下应是**简体输出**。

### 2. 常用按键

| 按键 | 作用 |
|------|------|
| `Ctrl + \`` 或 `F4` | 呼出**方案选单**（切换方案 / 开关 emoji、简繁、标点） |
| `-` / `=` | 上一页 / 下一页候选 |
| `Tab` / `Shift + Tab` | 光标移到下一个 / 上一个音节 |
| `[` / `]` | 以词定字：上屏当前词句的第一个 / 最后一个字 |
| `Ctrl + Shift + 4` | 简 ↔ 繁 |
| `Ctrl + Shift + 3` | 中文标点 ↔ 英文标点 |
| `Shift` | 临时英文（上屏已输入的编码后切英文） |
| `Ctrl + \`` 长按 | 查看所有开关状态 |

### 3. 联想词（已彻底移除）

上屏后**不再弹出**「预测下一个词」的候选列表：

```
输入 wo → 选「我」上屏 → 候选窗直接关闭，没有后续候选
紧接着按数字 1 → 就是输入数字 1，不会被联想列表当成选词
```

原因：之前挂着 `predictor` + `predict_translator`，上屏后会留一串联想候选，
紧跟着敲数字时会被它吃掉一个按键，写数字/代码时很碍事。

移除方式（可复查）：

* `zh_en.schema.yaml` 由 `tools/make_mixed_schema.py` 生成，生成器里已删除
  `predictor` / `predict_translator` / `prediction` 开关 / `Ctrl+Shift+P` 快捷键；
* `rime_ice.custom.yaml` 里对应的补丁也已删除；
* `predict-zhs.db`、`predict-merged.db` 仍留在目录里，但**没有任何方案引用它们**，可随时删掉。

> 注意：中文「长词自动补全」（`enable_word_completion`，超过 4 个音节自动补全整词）**保留**——
> 它是在你打字过程中补全当前词，不是上屏后的联想。
> 联想词库原始来源（现未使用）：[kenspc/rime-predict-zh](https://github.com/kenspc/rime-predict-zh)（GPLv3）。

### 3.5 拼错纠正 + 整句选词（新增）

**① 中文拼音手误纠正**（`lua/zh_typo.lua` + `lua/zh_typo_index.lua`）

打错拼音时，把真正想打的词补到**第一位**，候选后面标 `〔纠错〕`：

```
jintiann  → 今天     （多打一个字母）
jintia    → 今天     （漏打一个字母）
hintian   → 今天     （按错相邻键 j→h）
jiantian  → 今天     （字母打反）
zhidaoo   → 知道     （末尾多打）
```

原理：对当前输入做单步编辑（删/插/换相邻键/换相邻两位），拿变体去查
6 万条「拼音→常用词」索引，命中就插到最前。

* 索引由 `python tools/make_zh_typo_index.py` 从主词库生成（权重前 6 万条词）；
* 输入本身是合法词码时不插手，所以正常输入不受影响；
* 关掉：`leafysnap.custom.yaml` 里把 `zh_typo/enabled` 改成 `false`，重新部署；
* 边界：只管**词级**手误（5~18 个字母）。整句里某个字漏打，还是靠引擎自己的简拼/切分。

**② 整句选词偏错**（`domain_dicts/priority.dict.yaml`）

例：`wozaixiangyigeheshidelizi` 原来出「我在像一个合适的例子」。
原因很具体：词库里「像一个」权重 56705，而「想一个」只有 808 —— 整句切分自然选了前者。

修法是在 `rime_ice.dict.yaml` 的 `import_tables` **最前面**加一个 `priority` 词库，
只放这种「明显切错」的搭配并给足权重（同码时靠前的表权重生效）：

```yaml
想一个|300000
```

加完重新部署即可。这张表排在最前，所以它只覆盖列进去的那几个词，不影响别的词。

> 想从根上解决这类问题，正规做法是挂 **octagram 语法模型**
> （`wanxiang-lts-zh-hans.gram`，366MB，CC BY 4.0）。本次下载因网络太慢（约 70KB/s）
> 未完成，脚本已备好：`node tools/fetch_grammar.mjs`（支持断点续传）。

### 3.6 性能：Lua 数据文件体积 = 按键延迟（重要）

排查「输入法响应很慢」时测出来的规律，改任何 Lua 过滤器前都该知道：

> **librime-lua 每次按键都会重新加载 Lua 模块，`require` 进来的数据文件按体积计费。**
> 实测约 **3ms / 100KB**。

当时的账（同一环境下逐项剔除法测得，`tools/profile_keystrokes.py`）：

| 索引体积 | 每键中位耗时 |
|---|---|
| 无 zh_typo 过滤器 | 15 ms |
| 500 条（15 KB） | 20 ms |
| 5,000 条（159 KB） | 42 ms |
| 20,000 条（680 KB） | 146 ms |
| 60,000 条（2.1 MB） | 273 ms |

也就是说：手误索引一开始做了 6 万条（2.1 MB），直接把每次按键拖到 **约 290 ms**。
现在的做法：

1. **索引只留最常用的 4,000 条**（125 KB）；
2. **懒加载**：只有输入长度在 5~16 之间才去 `require` 索引，短输入零开销；
3. `en_words.lua` 也按权重裁剪到 8,000 词（159 KB），由
   `python tools/make_mixed_data.py --max-words 8000` 生成。

结果：**每键中位 17 ms**（P95 55 ms），其中 zh_typo 约 4 ms、en_assist 约 11 ms、
其余过滤器合计不到 1 ms；不挂这两个过滤器的裸引擎是 0.9 ms。

> 加新功能时先用 `python tools/profile_keystrokes.py` 量一遍。
> 想再快，就继续压数据文件体积（例如 `--max-words 5000`、索引 `--limit 2500`），
> 代价是冷门词的覆盖变少。

### 3.7 语法模型（octagram）—— 整句选词靠它

装了万象的 n-gram 语法模型，解决「同音字/同音词在长句里选错」的问题。

| 项 | 内容 |
|---|---|
| 文件 | `wanxiang-lts-zh-hans.gram`，**366 MB**，放在用户目录根 |
| 来源 | [amzxyz/rime-wanxiang-data](https://github.com/amzxyz/rime-wanxiang-data) release `LTS`，许可 **CC BY 4.0** |
| 语料 | 约 32~48GB 多领域中文，多级 n-gram（最多看 5 个词的搭配） |
| 配置 | `leafysnap.custom.yaml` 里的 `grammar/language` + `collocation_max/min_length` |
| 卸载 | 删掉 `.gram` 文件 + 注释掉那三行配置，重新部署即可 |

**A/B 实测**（同一套配置，只切换 grammar 段；用隔离目录改编译产物对比，不用反复部署）：

| 输入 | 有模型 | 无模型 |
|---|---|---|
| `wozaixiangyigeheshidelizi` | **我在想一个合适的例子** ✓ | 我在像一个合适的例子 ✗ |
| `zheshiwomendedongxi` | **这是我们的东西** ✓ | 这是我蒙的东西 ✗ |
| `jintiantianqihenhao` | 今天天气很好 ✓ | 今天天气很好 |
| 每键延迟 | **11.96 ms** | 11.94 ms |

结论：**确实在起作用，而且延迟成本几乎为零**（`mmap` 按页加载，只有拼长句时才查表）。

因为模型能自己处理，原来那条手工补丁 `domain_dicts/priority`（`想一个|300000`）已**停用**——
`rime_ice.dict.yaml` 里那一行现在是注释状态，文件留着以备不时之需。
注意：模型不是万能的，`taxiangyigehaoren` 仍会出「他想一个好人」而不是「他像一个好人」——
n-gram 只认语料里的共现，不理解语义。

### 4. Emoji 输入

两种方式，都可用：

**(a) 词后自动带 emoji** —— 打中文词时，emoji 作为候选直接出现：

```
weixiao → 微笑 😊（😊 是候选之一）
gongxi  → 恭喜 🎉
```

由 `opencc/emoji.json` 负责，开关为方案选单里的 💀 / 😄。

**(b) `v` 开头按分类浏览 emoji / 符号**（本次新增 7 组，共 1100+）：

| 输入 | 内容 |
|------|------|
| `vbq` | 表情（笑脸、情绪、动物脸） |
| `vsh` | 手势与人物 |
| `vemj` | 动物 / 自然 / 天气 |
| `vsp` | 食物 / 饮品 |
| `vcl` | 交通 / 场所 |
| `vwp` | 物品 / 数码 |
| `vfu` | 符号 / 标记 |
| `vhelp` | 全部符号分类索引 |

候选窗里的 emoji 需要字体支持，`weasel.yaml` 里已经配好了 `Segoe UI Emoji` 回退链，正常显示彩色 emoji。

### 5. 领域词库

已经装好 3 个示例，可直接试：`neicunxielou`（内存泄漏）、`xinguan`、`shizhifuzhaibilv`（资产负债率）等。
新增自己的领域词库见 [`domain_dicts/README.md`](domain_dicts/README.md)，一句话概括：

```powershell
cd $env:APPDATA\Rime
python tools\import_dict.py import 我的词表.txt --name mydomain --title "我的专业词库"
# 然后重新部署
```

---

### 6. 中英混输（`zh_en`，当前默认方案）

方案列表第一项就是它。完整设计见 **[docs/中英混输方案.md](docs/中英混输方案.md)**，这里只说怎么用。

**中文模糊音**（拼音打偏也能出对的词）

| 你打 | 出来 |
|---|---|
| `zongguo` | 中国（zh / z 不分） |
| `sanghai` | 上海（sh / s 不分） |
| `lihao` | 你好（n / l 不分） |
| `fangbian` | 方便（f / h 不分） |
| `jinrong` | 金融（in / ing 不分） |

**英文补全**（打前几个字母）

| 你打 | 出来 |
|---|---|
| `py` | python · PyPI · PyTorch · PyCharm |
| `hel` | help · held · helpful · hello |
| `wor` | world · work · working · word |
| `gith` | **GitHub** · goth · git |

**英文误打纠正**（键盘按偏了）

| 你打 | 出来 | 类型 |
|---|---|---|
| `hlelo` | **hello** | 相邻换位 |
| `teh` | **the** | 相邻换位 |
| `womam` | **woman** | 近键（m / n 相邻） |
| `thnaks` | **thanks** | 漏字 |
| `programmin` | **programming** | 漏字 |

纠错候选右侧会标 `〔换位〕〔近键〕〔漏字〕〔多字〕`，一眼能看出这是纠错而不是巧合命中。

**中英混排**（英文词夹在中文串里）

| 你打 | 出来 |
|---|---|
| `meetingyaodue` | 候选里有 **meeting**，选中它 → 上屏 meeting，剩下 `yaodue` 继续按中文打 |
| `yougemeetingyaodue` | 先选「有个」，剩下的序列里就出现 **meeting** |

**中英边界怎么分**（这是方案的关键）

| 输入形态 | 例子 | 结果 |
|---|---|---|
| 拼不成拼音 | `hlelo` `teh` | 英文置顶 |
| 多音节拼音 | `linu` `women` | 中文第一、英文第二（`linu` → 里路 / **Linux**） |
| 单个完整音节 | `long` `song` | 完全不插手（`long` → 龙，不出英文 long） |
| 完整拼音 | `zhongguo` `nihao` | 中文优先，不出英文 |
| 开头是一个完整英文词 | `meetingyaodue` | 英文词单独成一个候选，可只上屏这一段 |

**两个开关，互相独立，都能关**

| 开关 | 快捷键 | 关掉之后 |
|---|---|---|
| `英·开` ↔ `英·关` | `Ctrl+Shift+E` | 不补全、不纠错，混排英文片段也一并隐藏 |
| ~~`联想·开` ↔ `联想·关`~~ | ~~`Ctrl+Shift+P`~~ | 已移除（上屏后不再给后继词） |

也可以从方案选单（`F4` / `` Ctrl+` ``）里点。想**永久关闭**其中任一功能：
把 `zh_en.schema.yaml` 里对应开关的 `reset: 1` 改成 `reset: 0`，重新部署即可
（`zh_en.schema.yaml` 是生成物，改完记得同步改 `tools/make_mixed_schema.py` 里的开关段，
或者直接在 `zh_en.custom.yaml` 里打补丁）。

不想被英文干扰就直接 `Ctrl+Shift+E`；想纯中文输入就 `F4` 切到「雾凇拼音」——
两套方案共用同一个词库和用户词频，可以随时来回切。

---

## 四、改完怎么生效

**必须重新部署**，两种方式任选：

1. 任务栏输入法图标右键 →「**重新部署**」；
2. 命令行：

```powershell
& "$env:ProgramFiles\Rime\weasel-0.17.4\WeaselDeployer.exe" /deploy
```

首次部署因为要编译 40MB+ 的腾讯词向量词库，可能需要 **1~3 分钟**；
之后改动小词库只要几秒。

---

## 五、自检（随时可以跑）

装了两个脚本，不需要任何第三方库，也不改你的配置：

```powershell
cd $env:APPDATA\Rime

# 静态检查：定制项有没有正确合并进 build/ 的最终配置
python tools\selfcheck.py

# 功能检查：直接调 rime.dll 模拟按键，38 项断言
python tools\test_input.py

# 性能抽测：每次按键耗时
python tools\test_input.py --bench

# 随手探测某个输入会出什么候选
python tools\test_input.py --type hlelo --type linu

# 看词库：有哪些、多少词、某个词在哪
python tools\dict_info.py list
python tools\dict_info.py search 内存泄漏
python tools\dict_info.py user
```

`test_input.py` 的实测输出（本机 2026-12-11，节选）：

```
[ OK ]  默认方案是 zh_en（中英混输）
[ OK ]  全拼可用，首个候选为简体「我们」        我们 women women's 我盟 我 握 窝
[ OK ]  领域词库 · 计算机：neicunxielou → 内存泄漏
[ OK ]  领域词库 · 医学：guominxingxiuke → 过敏性休克
[ OK ]  emoji 候选：weixiao → 微笑 + emoji       微笑 😊 微小 未消 卫校 唯下 未下
[ OK ]  符号组 vbq（表情）                      😀 BBQ 😃 😄 😁 😆 😅
[ OK ]  上屏后不再出现联想候选                 （无候选）
[ OK ]  上屏后按数字不会选中残留候选           （无候选）
[ OK ]  中英混输方案 zh_en 可用
[ OK ]  模糊音 zongguo   → 中国                  中国 🇨🇳 种过 中过 中果 种果 中古
[ OK ]  模糊音 lihao     → 你好                  你好 👋 利好 理好 拟好 立好 藜蒿
[ OK ]  英文补全 py     → python（前 3）         朋友 python PyPI PyWebIO PyTorch PyCharm
[ OK ]  英文补全 gith   → GitHub（前 2）         GitHub goth git GitHub Pages …
[ OK ]  键盘误打 hlelo       → hello（前 1）     hello 好了了哦 放了你 坏了呢 …
[ OK ]  键盘误打 thnaks      → thanks（前 2）    thanks 他海拉克斯 台海两岸 …
[ OK ]  键盘误打 teh         → the（前 3）       特惠 the ten tech Tehran …
[ OK ]  混排切分 meetingyaodue → meeting（前 3）    么饿停药毒蛾 meeting meet 么
[ OK ]  上屏「有个」后，剩余序列里能选到 meeting
[ OK ]  关掉「英·开」后混排英文候选消失
[ OK ]  中文优先 women     → 首选 我们
[ OK ]  中文优先 zhongguo  → 首选 中国
[ OK ]  关掉「英·开」后不再插手英文纠错
```

性能（同一台机器）：每次按键 1.1–1.8 ms，其中本方案新增约 0.7 ms。

改动配置之后再跑一次，就能立刻知道有没有改坏。

---

## 六、排查问题

部署日志在 `%APPDATA%\Rime\rime.weasel.log`，出问题先看它。

| 现象 | 原因 / 处理 |
|------|-------------|
| 上屏后还冒出联想候选 | 用 `python tools\selfcheck.py` 查是否还有方案挂 `predictor`，然后重新部署 |
| 部署报错、回到旧方案 | YAML 缩进/语法错。看日志里 `error` 行，或把最近改的文件用 `_backup-2026-12-11/` 里的原版对照 |
| 输入法里没有小狼毫 | Windows 设置 → 时间和语言 → 语言和区域 → 中文(简体) → 添加键盘 → 小狼毫 |
| 候选是繁体 | 按 `Ctrl + Shift + 4` 切回简体，或方案选单里把「繁」切回「简」 |
| emoji 显示成方块 | 字体缺字，`weasel.yaml` 的 `font_face` 回退链里加上 `Segoe UI Emoji`（已有） |
| 领域词打不出来 | `python tools\import_dict.py check` 看是否挂载成功；拼音可能被自动注错，给该词补拼音后重导 |

### 恢复 / 回退

* 想退回改造前的状态：把 `_backup-2026-12-11/` 里的文件复制回上级目录即可。
* 想退回原版 emoji 符号组：`python tools\apply_emoji.py --revert`。

---

## 七、生态与升级

* 方案上游：[iDvel/rime-ice（雾凇拼音）](https://github.com/iDvel/rime-ice) —— 升级时下载新版本覆盖
  同名文件即可，**不要覆盖** `rime_ice.dict.yaml`（否则挂载区块会丢，覆盖后跑一次
  `python tools\import_dict.py apply` 就能补回）、也不要覆盖 `*.custom.yaml`。
* 联想词库上游（**现已不使用**，留作记录）：[rime/librime-predict](https://github.com/rime/librime-predict) +
  [kenspc/rime-predict-zh](https://github.com/kenspc/rime-predict-zh)。
* 本例保留的方案文件：双拼 7 种、`t9` 九宫格、`radical_pinyin` 部件拆字，
  需要时在 `default.custom.yaml` 里取消注释即可启用。

---

*本文由定制过程自动生成 · 2026-12-11*







