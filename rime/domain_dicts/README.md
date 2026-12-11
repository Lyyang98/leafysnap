# 领域词库（domain_dicts）

这里是「专业词汇」的落点。每导入一个词表，就会生成一个 `.dict.yaml`，
并自动挂到 `rime_ice.dict.yaml` 的 `import_tables` 区块里，和主词库一起参与组句。

当前已装好的 13 个。**优先取自长期维护的开源词库**，逐项出处与许可见
**[NOTICES.md](NOTICES.md)**，换版与更新流程见 **[docs/领域词库来源.md](../docs/领域词库来源.md)**：

| 名称 | 说明 | 词条 | 来源 | 许可 |
|------|------|------|------|------|
| `it` | 信息技术 | 268 | THUOCL + 补充 | MIT |
| `medical` | 医学 | 392 | THUOCL + 补充 | MIT |
| `finance` | 财经 | 297 | THUOCL + 补充 | MIT |
| `law` | 法律 | 396 | THUOCL | MIT |
| `net_slang` | 网络流行语 | 423 | web_slang（上游中文维基） | CC BY-SA 4.0 |
| `ai` | 人工智能 | 529 | ai-glossary-mandarin + 补充 | CC BY-SA 4.0 |
| `lol` | 英雄联盟（英雄名/称号/术语） | 407 | Riot Data Dragon | 官方数据 |
| `lol_items` | 英雄联盟（装备） | 515 | Riot Data Dragon | 官方数据 |
| `lol_en` | 英雄联盟（英文） | 199 | Riot Data Dragon | 官方数据 |
| `arc_raiders` | 弧光猎人（中文） | 109 | 官方定名 + 报道 | 名词 |
| `arc_raiders_en` | 弧光猎人（英文） | 50 | Embark 官方用词 | 名词 |
| `se` | 软件工程 | 103 | 人工整理（无开源上游） | — |
| `telecom` | 通信 | 97 | 人工整理（无开源上游） | — |
| `mech` | 机械设计 | 147 | 人工整理（无开源上游） | — |

（`lol_items` 与 `mech` 不在上面 13 个里的是因为按目录统计含 14 个文件，词条合计 3,671。）

合计 **3,671 条**。不想被某个领域干扰就 `disable` 它，随时可 `enable` 回来。

---

## 一、导入自己的词表

准备好 UTF-8 纯文本（记事本另存为 UTF-8 即可），一行一个词，然后：

```powershell
cd $env:APPDATA\Rime

# 最简：只给词
python tools\import_dict.py import 我的词表.txt --name cet6 --title "大学英语六级"

# 也可以调权重（默认 600，越大越靠前）
python tools\import_dict.py import 我的词表.txt --name cet6 --weight 1200

# 导入但不启用，之后随时开
python tools\import_dict.py import 我的词表.txt --name cet6 --disable
```

### 支持的行格式

```
内存泄漏                          ← 只有词，拼音由 Rime 依字表自动注音（推荐）
内存泄漏|800                      ← 词 | 权重
内存泄漏|nei cun xie lou          ← 词 | 拼音（多音字注错时用它纠正）
内存泄漏|nei cun xie lou|800      ← 词 | 拼音 | 权重
```

* `#` 开头是注释，空行忽略；
* 列分隔符用 `|` 或 TAB 都行；
* 拼音可以只给部分词——只要有一个词带了拼音，其余没带的会自动补。

> 拼音不是必须的。不写拼音时 Rime 会按方案字表自动注音，
> 像「重载（chong zai / zhong zai）」这种多音字词偶尔会注错，
> 那时把该词的拼音补上重新导入即可。

### 常用子命令

```powershell
python tools\import_dict.py list            # 看已导入的领域词库
python tools\import_dict.py check           # 体检：文件在不在、有没有挂载
python tools\import_dict.py disable medical # 临时关掉
python tools\import_dict.py enable  medical # 再打开
python tools\import_dict.py apply           # rime_ice.dict.yaml 被覆盖后，重写挂载区块
```

改完都要**重新部署**才生效：托盘图标右键 →「重新部署」。

---

## 二、权重怎么定

| 权重 | 效果 | 适用 |
|------|------|------|
| 100~300 | 沉在候选后面 | 大而杂的补充词库 |
| 600（默认） | 没有常用词竞争时才出现 | 一般专业词汇 |
| 1000~2000 | 与常用词平起平坐 | 你天天用、希望第一眼看到的词 |
| 3000+ | 基本置顶 | 极少数核心词，慎用 |

同一个拼音有多个候选时按权重排序；不同拼音互不影响。
所以调权重只需要考虑「这个词会不会和其它常用词抢同一个拼音」。

---

## 三、现成词库从哪来

1. **Rime 生态的成品 `.dict.yaml`** —— 直接丢进本目录，再用 `import_dict.py` 挂载
   （或者干脆手工在 `rime_ice.dict.yaml` 的区块里加一行）。
   * 雾凇拼音扩展词库：<https://github.com/iDvel/rime-ice>
   * Rime 官方词库合集：<https://github.com/rime-aca/dictionaries>
   * 各种行业词库（中医、法律、编程、股票……）在 GitHub 搜 `rime 词库` 即可找到。

2. **纯文本词表** —— 用本工具导入（多数教程、术语表、Excel 导出的 txt 都属于这一类）。
   把 Excel 的一列复制到记事本存成 UTF-8 就是合格输入。

3. **搜狗 / QQ 细胞词库（`.scel`）** —— 需要先转成文本，再用本工具导入。
   常用做法：用「深蓝词库转换」或 `sel2txt` 之类的工具把 `.scel` 转成 txt。
   本工具不直接解析 `.scel` 二进制（格式随版本变化，容易出错）。

4. **你自己公司的产品名 / 项目名 / 人名** —— 这才是最值的：
   把常用但打不出来的专有名词攒成一个 txt，`--weight 2000` 导入，立刻见效。

---

## 四、升级 rime-ice 之后

上游的 `rime_ice.dict.yaml` 一旦被新版本覆盖，挂载区块会丢（词库还在，只是没挂上）。
一条命令补回来：

```powershell
python tools\import_dict.py apply
python tools\import_dict.py check    # 确认
```

然后重新部署。`registry.json` 记录了所有导入过的词库，所以这个操作是无损的。

---

## 五、性能提示

词库越大，部署越久。当前这套（主词库 98 万条 + 3 个领域词库）首次部署约 1 分钟。

* 单次加几百到几千词，部署时间几乎无感；
* 加几万词的巨型词库，部署会明显变慢，建议按需 `disable`；
* `domain_dicts/` 里不要放不是 `.dict.yaml` 的大文本文件（会被忽略，但没必要）。

---

## 六、目录说明

```
domain_dicts/
├── sources/            ← 词表源文件（纯文本，可随意放）
├── *.dict.yaml         ← 生成的 Rime 词库（由工具生成，别手改）
├── registry.json       ← 导入记录（工具维护）
└── .rime_ice.dict.yaml.bak  ← 第一次改 rime_ice.dict.yaml 时的原始备份
```
