#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
中英混输方案生成器
==================

以雾凇拼音 rime_ice.schema.yaml 为基底，生成 zh_en.schema.yaml：

  1. 方案标识改成 zh_en /「中英混输」（共用 rime_ice 词库，不另建词库）
  2. 打开中文模糊音（拼音混淆），默认 common 档
  3. 挂上英文识别器 lua_translator@*en_assist（补全 + 键盘误打纠正）
  4. 挂上联想词 predictor / predict_translator
  5. 新增开关：联想、英文识别

用法：
    python tools/make_mixed_schema.py                  # 默认 common 模糊音
    python tools/make_mixed_schema.py --fuzzy full     # 更宽的模糊音
    python tools/make_mixed_schema.py --fuzzy none     # 关闭模糊音

升级 rime-ice（覆盖 rime_ice.schema.yaml）之后，重跑本脚本即可重新生成。
生成后必须重新部署才生效。
"""

import argparse
import os
import re
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
SRC = os.path.join(ROOT, "rime_ice.schema.yaml")
DST = os.path.join(ROOT, "zh_en.schema.yaml")

SCHEMA_BLOCK = """schema:
  schema_id: zh_en
  name: 中英混输
  version: "2026-12-11"
  author:
    - Dvel
    - 定制（雾凇拼音派生）
  description: |
    中英混输 · 全拼
    中文：拼音模糊音（平翘舌 / 前后鼻音 / n-l / f-h）
    英文：单词补全 + 键盘相邻键误打纠正
    基底：雾凇拼音 https://github.com/iDvel/rime-ice
  dependencies:
    - melt_eng        # 英文输入，作为次翻译器挂载
    - radical_pinyin  # 部件拆字，反查及辅码
    - enword          # 英文单词词库（中英混排切分用）"""

SWITCHES = """  - name: prediction
    states: [ 联想·关, 联想·开 ]
    reset: 1
  - name: en_assist
    states: [ 英·关, 英·开 ]
    reset: 1"""

# 模糊音：默认档
FUZZY_COMMON = """    ### 中文模糊音（拼音混淆）· common
    # 平翘舌：zh/z ch/c sh/s
    - derive/^([zcs])h/$1/
    - derive/^([zcs])([^h])/$1h$2/
    # n / l
    - derive/^n/l/
    - derive/^l/n/
    # f / h
    - derive/^f/h/
    - derive/^h/f/
    # 前鼻音 / 后鼻音
    - derive/in$/ing/
    - derive/ing$/in/
    - derive/en$/eng/
    - derive/eng$/en/
    - derive/an$/ang/
    - derive/ang$/an/"""

# 模糊音：更宽（再加 ian/iang、uan/uang、ong/eng、r/l）
FUZZY_FULL = """    ### 中文模糊音（拼音混淆）· full
    # 平翘舌：zh/z ch/c sh/s
    - derive/^([zcs])h/$1/
    - derive/^([zcs])([^h])/$1h$2/
    # n / l、r / l
    - derive/^n/l/
    - derive/^l/n/
    - derive/^r/l/
    - derive/^l/r/
    # f / h
    - derive/^f/h/
    - derive/^h/f/
    # 前鼻音 / 后鼻音
    - derive/in$/ing/
    - derive/ing$/in/
    - derive/en$/eng/
    - derive/eng$/en/
    - derive/an$/ang/
    - derive/ang$/an/
    - derive/ian$/iang/
    - derive/iang$/ian/
    - derive/uan$/uang/
    - derive/uang$/uan/
    # ong / eng
    - derive/ong$/eng/
    - derive/eng$/ong/"""

CONFIG_BLOCK = """

########################################################################
# 中英混输 · 定制配置
########################################################################

# 联想词（上屏单字后预测下一个字词）；词库文件：predict-zhs.db
predictor:
  db: predict-zhs.db
  max_candidates: 5
  max_iterations: 2

# 英文识别器（lua/en_assist.lua）
en_assist:
  min_len: 2            # 至少几个字母才出手
  typo_min_len: 3       # 至少几个字母才做误打纠正
  max_cands: 6          # 补全候选上限
  short_limit: 3        # 输入不超过这么长时，英文候选插到第 2 位，不抢简拼首选
  enable_typo: true

# 中英混排分词（enword.dict.yaml + script_translator@enword）：
# 英文词库的 prism 里只有英文单词本身，所以打 meetingyaodue 时
# 它能单独识别出 meeting 这个前缀，选中即上屏，后面的编码继续按中文解析。
enword:
  dictionary: enword
  enable_sentence: false     # 不造句，只认单个词
  enable_completion: false   # 不做前缀补全（补全交给 en_assist，避免候选洪水）
  enable_user_dict: false
  initial_quality: 1.2
  comment_format:
    - xform/.*//
"""


def block_end(lines, start, indent_test):
    """从 start 开始，返回到最后一个满足 indent_test 的行下标"""
    end = start
    for i in range(start + 1, len(lines)):
        if indent_test(lines[i]):
            end = i
        else:
            break
    return end


def main(argv=None):
    parser = argparse.ArgumentParser(description="生成中英混输方案 zh_en.schema.yaml")
    parser.add_argument("--fuzzy", choices=["common", "full", "none"], default="common",
                        help="中文模糊音档位（默认 common）")
    args = parser.parse_args(argv)

    if not os.path.exists(SRC):
        raise SystemExit("找不到 %s，请确认这是 Rime 用户目录。" % SRC)

    with open(SRC, "r", encoding="utf-8") as fp:
        text = fp.read()
    lines = text.split("\n")
    # 丢掉上游文件的头部注释，避免生成后出现两层标题
    while lines and (lines[0].startswith("# Rime schema") or lines[0].startswith("# encoding")
                     or lines[0].strip() == ""):
        lines.pop(0)

    def expect(pred, what):
        for i, line in enumerate(lines):
            if pred(line):
                return i
        raise SystemExit("在 rime_ice.schema.yaml 里找不到锚点：%s（上游结构变了？）" % what)

    # ---------- 1. schema 块 ----------
    i = expect(lambda l: l.rstrip() == "schema:", "schema:")
    j = block_end(lines, i, lambda l: l.strip() == "" or l.startswith("  ") or l.startswith("    "))
    # 块末尾要停在最后一个非空行
    while j > i and lines[j].strip() == "":
        j -= 1
    lines[i:j + 1] = SCHEMA_BLOCK.split("\n")

    # ---------- 2. switches ----------
    i = expect(lambda l: l.rstrip() == "switches:", "switches:")
    j = block_end(lines, i, lambda l: l.strip() != "")
    lines[j + 1:j + 1] = SWITCHES.split("\n")

    # ---------- 3. processors ----------
    i = expect(lambda l: l.rstrip() == "  processors:", "engine/processors:")
    lines.insert(i + 1, "    - predictor" + " " * 20 + "# 联想词")

    # ---------- 4. translators ----------
    i = expect(lambda l: l.rstrip() == "  translators:", "engine/translators:")
    lines.insert(i + 1, "    - predict_translator" + " " * 10 + "# 联想词")

    # 英文单词库翻译器：prism 里只有英文词本身，
    # 所以 meetingyaodue 能被识别出「meeting」这个前缀，生成只覆盖前 7 个字母的候选。
    i = expect(lambda l: l.strip() == "- script_translator", "script_translator")
    lines.insert(i + 1, "    - script_translator@enword" + " " * 6 + "# 英文单词（中英混排切分）")

    i = expect(lambda l: "table_translator@cn_en" in l, "table_translator@cn_en")
    # 英文识别器挂在 filters 里：
    #   translator 对 3 字母以内的简拼输入不会被查询；
    #   还必须排在 long_word_filter / reduce_english_filter 之后，否则顺序会被它们打乱。
    i = expect(lambda l: "lua_filter@*reduce_english_filter" in l, "lua_filter@*reduce_english_filter")
    lines.insert(i + 1, "    - lua_filter@*en_assist" + " " * 8 + "# 英文补全 + 键盘误打纠正")

    # 多个方案共用 rime_ice 词库时，必须各用各的 prism 名字，否则会互相覆盖拼写索引
    i = expect(lambda l: l.strip().startswith("dictionary: rime_ice")
               and not l.startswith("    "), "translator/dictionary: rime_ice")
    lines.insert(i + 1, "  prism: zh_en" + " " * 12 + "# 独立拼写索引，避免与 rime_ice 方案互相覆盖")

    # 快捷键：Ctrl+Shift+E 开关英文识别，Ctrl+Shift+P 开关联想
    i = expect(lambda l: l.strip().startswith("search:") and l.startswith("  "),
               "key_binder/search")
    lines[i + 1:i + 1] = [
        "  bindings:",
        "    - { when: always, toggle: en_assist, accept: Control+Shift+e }   # 英·开/关",
        "    - { when: always, toggle: prediction, accept: Control+Shift+p }  # 联想·开/关",
    ]

    # ---------- 5. 模糊音 ----------
    if args.fuzzy != "none":
        i = expect(lambda l: l.rstrip() == "  algebra:", "speller/algebra:")
        rules = (FUZZY_COMMON if args.fuzzy == "common" else FUZZY_FULL).split("\n")
        lines[i + 1:i + 1] = rules

    # ---------- 6. 末尾追加配置 ----------
    out = "\n".join(lines).rstrip("\n") + "\n" + CONFIG_BLOCK

    header = (
        "# Rime schema\n"
        "# encoding: utf-8\n"
        "#\n"
        "# 本文件由 tools/make_mixed_schema.py 生成（基底：雾凇拼音 rime_ice.schema.yaml）\n"
        "# 直接改这里会被下次生成覆盖：要改就改脚本，或改 zh_en.custom.yaml 打补丁。\n"
        "# 模糊音档位：%s\n"
        "#\n"
        "\n"
    ) % args.fuzzy

    with open(DST, "w", encoding="utf-8", newline="\n") as fp:
        fp.write(header + out)

    print("已生成 %s（模糊音：%s）" % (DST, args.fuzzy))
    print("下一步：重新部署 → 托盘菜单【重新部署】，然后在方案选单（F4）里选「中英混输」。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
