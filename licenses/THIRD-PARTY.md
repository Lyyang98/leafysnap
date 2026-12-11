# 第三方来源与许可

本仓库的配置建立在若干开源项目之上，`rime/` 里的基础文件来自上游。
本仓库整体按 **GPL-3.0** 发布（因为主体是 GPL-3.0 的雾凇拼音配置的衍生作品）。

| 组件 | 来源 | 许可 | 在本仓库中的位置 |
|---|---|---|---|
| 雾凇拼音 rime-ice | <https://github.com/iDvel/rime-ice> | GPL-3.0 | `rime/default.yaml`、`rime/rime_ice.*`、`rime/cn_dicts/`、`rime/en_dicts/`、`rime/lua/`（除本仓库新增的三个脚本）、`rime/opencc/`、`rime/double_pinyin_*.schema.yaml`、`rime/t9.schema.yaml` 等 |
| 联想词库 | <https://github.com/kenspc/rime-predict-zh> + <https://github.com/rime/librime-predict> | GPL-3.0 | `rime/predict-zhs.db`、`rime/predict-merged.db` |
| 小狼毫 Weasel | <https://github.com/rime/weasel> | GPL-3.0 | 安装脚本会自动下载安装；仓库不含其二进制 |
| Emoji 转换表 | rime-ice 自带（源自 opencc 生态） | 见上游 | `rime/opencc/emoji.json` |
| 英文词频 | <https://github.com/first20hours/google-10000-english> | 公开数据（Google Trillion Word Corpus 派生） | `rime/data/en_freq.txt` |
| 英雄联盟名词 | Riot Data Dragon（<https://developer.riotgames.com/docs/lol>） | Riot 游戏素材使用政策 | `rime/data/lol/*.json`、`rime/domain_dicts/lol*.dict.yaml` |

## 本仓库自己的东西

以下目录/文件是本次定制新增的，同样以 GPL-3.0 发布：

- `rime/zh_en.schema.yaml` + `rime/zh_en.custom.yaml`：中英混输方案（生成物 + 补丁层）
- `rime/lua/en_assist.lua`、`rime/lua/en_words.lua`、`rime/lua/pinyin_syllables.lua`：英文补全 / 误打纠正识别器
- `rime/enword.schema.yaml`、`rime/enword.dict.yaml`：中英混排切分专用词库
- `rime/domain_dicts/`：领域词库（13 组，2,253 词）与它们的纯文本源
- `rime/tools/`：导入器、emoji 注入、自检、模拟打字测试等脚本
- `install.ps1`、`install.cmd`、`scripts/`：部署工具
- `rime/rime_ice.custom.yaml`、`rime/weasel.custom.yaml`、`rime/default.custom.yaml`：定制补丁层

## 改动上游文件的说明

为了挂载领域词库、注入 emoji 符号组，以下**上游文件被有意修改过**
（所以它们被标记为 `source=local`，安装时不会被上游内容覆盖）：

- `rime/rime_ice.dict.yaml`：底部 `import_tables` 里增加了 `domain_dicts/*` 挂载区块
- `rime/symbols_v.yaml`：注入了 7 组 emoji 分类符号（`tools/apply_emoji.py` 维护）

升级 rime-ice 时，这两个文件不要用上游版本覆盖；如需重置，
`python rime/tools/import_dict.py apply` 可以把挂载区块写回去。
