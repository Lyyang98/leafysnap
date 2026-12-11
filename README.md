# leafysnap

> 我自己的 Windows 小狼毫（Rime / Weasel）输入法配置：**雾凇拼音 + 中英混输 + 上屏联想 + 领域词库**。
> 整个配置连同词库、工具一起放进 Git，换一台电脑一条命令还原。

```powershell
git clone git@github.com:Lyyang98/leafysnap.git
cd leafysnap
.\install.ps1
```

不想用 Git？下载 Release 里的 `leafysnap-<版本>-setup.exe`，双击装完就好（也有 `-full.zip`，解压双击 `install.cmd`）。

---

## 它和原版雾凇拼音差在哪

| 能力 | 效果 | 怎么用 / 开关 |
|---|---|---|
| **中英混输**（方案 `zh_en`，默认） | 打拼音不被打扰，打英文能补全、能纠错，还能中英混排 | `Ctrl+Shift+E` 开关 |
| **上屏联想** | 打完一个字上屏，候选窗自动接下一个常用词 | `Ctrl+Shift+P` 开关 |
| **Emoji** | 中文词候选里直接带 emoji；`v` 开头按分类查符号 | `F4` 方案选单里切换 |
| **拼音模糊音** | `zongguo`→中国、`sanghai`→上海、`lihao`→你好、`fangbian`→方便 | 默认开，可改档位 |
| **英文补全 / 误打纠正** | `py`→python、`gith`→GitHub、`hlelo`→hello、`teh`→the | 随中英混输一起开关 |
| **领域词库 13 组** | AI / 医学 / 金融 / 机械 / 软件工程 / 电信 / 网络用语 / 英雄联盟（中·英·装备）/ 计算机 / 弧光猎人（中·英） | 挂载在 `rime_ice.dict.yaml` |
| **词库工具** | 导入词表、查词、配置自检、模拟真实打字测试 | `rime/tools/` |

方案一览（`F4` 或 `` Ctrl+` `` 呼出选单）：

- `zh_en` — 中英混输（**默认**）：全拼 + 模糊音 + 英文能力
- `rime_ice` — 雾凇拼音原方案（纯中文）
- 双拼 7 种、`t9` 九宫格、`radical_pinyin` 部件拆字已经在仓库里，取消 `default.custom.yaml` 里对应注释即可启用

---

## 安装

### 1. setup.exe（推荐，最省事）

下载 Release 里的 `leafysnap-<版本>-setup.exe`，双击，下一步到底。

- 目标目录自动取小狼毫的用户目录（注册表里自定义过的也能对上）
- 装完自动打开一个控制台窗口完成部署，首次编译词库 1~3 分钟
- 会出现在「应用和功能」里，卸载只删配置，不删你的用户词库
- 静默安装：`leafysnap-1.0.0-setup.exe /VERYSILENT /SUPPRESSMSGBOXES /NORESTART`
- 自定义目录：`/DIR="D:\Rime"`；目录与小狼毫当前配置目录不一致时不会自动部署

### 2. Git（想改配置就选这个）

```powershell
git clone git@github.com:Lyyang98/leafysnap.git
cd leafysnap
.\install.ps1
```

`install.ps1` 会依次：检查配置树完整性 → 检查（必要时安装）小狼毫 → 备份会被覆盖的旧配置 → 复制到 `%APPDATA%\Rime` → 调用 `WeaselDeployer.exe /deploy` → 跑自检。

常用参数：

```powershell
.\install.ps1 -DryRun          # 只看会做什么，不写文件
.\install.ps1 -Mode full       # 完全离线（文件缺一个就报错）
.\install.ps1 -SkipWeasel      # 只复制配置，不管小狼毫
.\install.ps1 -NoDeploy        # 不自动重新部署
.\install.ps1 -Test            # 装完顺便跑真实打字测试
```

### 3. 完整 zip（断网环境）

`leafysnap-<版本>-full.zip` → 解压 → 双击 `install.cmd`。

### 4. 只更新已有配置

```powershell
git pull
.\install.ps1
```

脚本幂等：内容相同的文件会跳过，被覆盖的旧文件进 `%APPDATA%\Rime\_leafysnap-backup-<时间戳>\`。

### 首次部署要等一会儿

第一次要编译 40MB+ 的腾讯词库，**1~3 分钟**；之后改小词库只要几秒。

### 装完要做的事

1. 如果输入法列表里还没有「小狼毫」：`Win+I` → 时间和语言 → 语言和区域 → 中文(简体) → 添加键盘 → 小狼毫
2. `Win + 空格` 切过去，试打：`zongguo`（中国）、`hlelo`（hello）、`neicunxielou`（内存泄漏）
3. `F4` 看看方案选单，联想 / emoji / 简繁都在里面
## 打包产物

```powershell
.\scripts\build-release.ps1      # 两个 zip
.\scripts\build-installer.ps1    # setup.exe（需要 Inno Setup 6）
```

| 产物 | 体积 | 说明 |
|---|---|---|
| `leafysnap-<版本>-setup.exe` | 14.4 MB | 双击安装，带卸载入口，可静默部署 |
| `leafysnap-<版本>-full.zip` | 16.8 MB | 解压双击 `install.cmd`，**断网可装** |
| `leafysnap-<版本>-slim.zip` | 1.7 MB | 只带定制，安装时联网补基础词库（需访问 `raw.githubusercontent.com`） |

产物在 `dist/`，附 `SHA256SUMS.txt`。打 exe 需要 Inno Setup 6：`winget install JRSoftware.InnoSetup`。
## 仓库结构

```
leafysnap/
├─ install.ps1              ← 一键安装 / 部署（核心）
├─ install.cmd              ← 双击运行 install.ps1
├─ rime/                    ← 与 %APPDATA%\Rime 同构的配置树，整体复制过去
│  ├─ default.custom.yaml     方案列表、候选数、F4 快捷键
│  ├─ rime_ice.custom.yaml    联想 / 简繁 / emoji 补丁层
│  ├─ zh_en.schema.yaml       中英混输方案（生成物）
│  ├─ zh_en.custom.yaml       中英混输补丁层（长期微调写这里）
│  ├─ weasel.custom.yaml      外观：配色、竖排、行内预编辑
│  ├─ rime_ice.dict.yaml      主词库索引，底部挂 domain_dicts/*
│  ├─ symbols_v.yaml         `v` 开头符号表（已注入 emoji 分组）
│  ├─ custom_phrase.txt       自定义短语
│  ├─ enword.schema.yaml      中英混排切分用的英文词库 schema
│  ├─ predict-zhs.db          联想词库（52,780 条）
│  ├─ cn_dicts/ en_dicts/     中文 / 英文词库
│  ├─ domain_dicts/           13 个领域词库 + 纯文本源 + registry.json
│  ├─ lua/                    引擎脚本；en_assist.lua 等三个是本仓库新增的
│  ├─ opencc/ data/           emoji 转换表、英文词频、LoL 数据
│  ├─ tools/                  导入器 / 自检 / 模拟打字测试
│  └─ docs/                   中英混输设计说明、领域词库来源
├─ installer/                 ← 打包成 setup.exe 用（Inno Setup 脚本 + 部署前后步骤）
├─ scripts/
│  ├─ fetch-upstream.ps1    ← 从上游补基础文件（多镜像重试）
│  ├─ export.ps1            ← 把本机 %APPDATA%\Rime 的改动导出回仓库
│  ├─ update-manifest.ps1   ← 刷新 upstream/manifest.json（大小 / sha256）
│  ├─ restore-backup.ps1    ← 从安装时自动生成的备份恢复
│  └─ build-release.ps1     ← 打 full / slim 安装包
├─ upstream/manifest.json   ← 文件总表：哪些是本地的、哪些来自上游
├─ docs/                    ← 安装部署、使用手册、维护、故障排查
└─ licenses/                ← 第三方来源与许可
```

---

## 日常怎么维护

**改配置**：直接在 `%APPDATA%\Rime` 里改（改完托盘菜单「重新部署」立即生效），然后导回仓库：

```powershell
.\scripts\export.ps1 -DryRun    # 先看差异
.\scripts\export.ps1            # 同步回 rime/，并刷新清单
git add -A; git commit -m "tweak: ..."; git push
```

**加领域词库**：

```powershell
cd $env:APPDATA\Rime
python tools\import_dict.py import 我的词表.txt --name mydomain --title "我的专业词库"
# 托盘「重新部署」
```

**升级上游雾凇拼音**：

```powershell
.\scripts\fetch-upstream.ps1 -Update    # 只刷新上游文件，不碰定制文件
.\scripts\update-manifest.ps1
git commit -am "chore: 升级 rime-ice"
```

**发布新版本**：`.\scripts\build-release.ps1 -Version 1.1.0`

细节见 [docs/维护与更新.md](docs/维护与更新.md)。

---

## 文档

| 文档 | 内容 |
|---|---|
| [docs/安装与部署.md](docs/安装与部署.md) | 全新机器从零装好；手动部署；恢复与卸载 |
| [docs/使用手册.md](docs/使用手册.md) | 按键表、联想、emoji、领域词库、中英混输怎么用 |
| [docs/维护与更新.md](docs/维护与更新.md) | 改配置、加词库、升级上游、打包发布 |
| [docs/打包与发版.md](docs/打包与发版.md) | **重新打包的完整流程**：两条命令、构建链路、四个坑、发版清单 |
| [docs/故障排查.md](docs/故障排查.md) | 部署失败、联想不出、emoji 方块、词打不出来… |
| [rime/docs/中英混输方案.md](rime/docs/中英混输方案.md) | 设计说明：中英边界怎么判定、为什么是 filter |
| [rime/docs/领域词库来源.md](rime/docs/领域词库来源.md) | 每个领域词库的词从哪来 |

---

## 设计上的几个约定

- **只打补丁，不改上游本体**：所有定制写在 `*.custom.yaml`；`rime_ice.schema.yaml` 等原方案文件保持上游语义，升级时可以直接覆盖。
- **方案之间拼写索引隔离**：`zh_en` 用 `prism: zh_en`，避免模糊音串到纯中文方案。
- **有意修改的两个上游文件**：`rime_ice.dict.yaml`（挂载领域词库）、`symbols_v.yaml`（注入 emoji 分组）。它们在 [upstream/manifest.json](upstream/manifest.json) 里标记为 `source=local`，任何自动更新都不会覆盖。
- **个人数据不入库**：`*.userdb/`、`sync/`、`user.yaml`、`installation.yaml`、`build/` 都不进仓库，换机器重新学词频。

## 许可

整体按 **GPL-3.0** 发布（主体是 GPL-3.0 的雾凇拼音配置的衍生作品）。第三方来源见 [licenses/THIRD-PARTY.md](licenses/THIRD-PARTY.md)。

## 致谢

[iDvel/rime-ice](https://github.com/iDvel/rime-ice)（雾凇拼音）· [rime/weasel](https://github.com/rime/weasel)（小狼毫）· [kenspc/rime-predict-zh](https://github.com/kenspc/rime-predict-zh)（联想词库）· [rime/librime-predict](https://github.com/rime/librime-predict)
