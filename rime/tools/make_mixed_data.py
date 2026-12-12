#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
中英混输方案 · 数据生成器
=========================

把仓库里的词库编译成 Lua 直接 require 的数据模块（免去运行时读文件、免去路径问题）：

  输入  en_dicts/en.dict.yaml  +  en_dicts/en_ext.dict.yaml   →  lua/en_words.lua
  输入  data/en_freq.txt（英文词频）+ 上一步                     →  词频权重
  输入  cn_dicts/8105.dict.yaml                              →  lua/pinyin_syllables.lua

用法：
    python tools/make_mixed_data.py
    python tools/make_mixed_data.py --check      # 只检查，不写文件
"""

import argparse
import datetime
import os
import re
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
EN_DICTS = [os.path.join(ROOT, "en_dicts", "en_ext.dict.yaml"),
            os.path.join(ROOT, "en_dicts", "en.dict.yaml")]
FREQ_PATH = os.path.join(ROOT, "data", "en_freq.txt")
SYL_SRC = os.path.join(ROOT, "cn_dicts", "8105.dict.yaml")
OUT_WORDS = os.path.join(ROOT, "lua", "en_words.lua")
OUT_SYL = os.path.join(ROOT, "lua", "pinyin_syllables.lua")
OUT_DICT = os.path.join(ROOT, "enword.dict.yaml")

WORD_RE = re.compile(r"^[A-Za-z][A-Za-z'-]*$")
SYL_RE = re.compile(r"^[a-z]+$")


def read_dict_body(path):
    """读出 .dict.yaml 里 ... 之后的正文行"""
    if not os.path.exists(path):
        return []
    body, started = [], False
    with open(path, "r", encoding="utf-8") as fp:
        for line in fp:
            line = line.rstrip("\r\n")
            if not started:
                if line.strip() == "...":
                    started = True
                continue
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            body.append(line)
    return body


def load_freq():
    """英文词频：第 1 行最常用"""
    rank = {}
    if not os.path.exists(FREQ_PATH):
        return rank
    with open(FREQ_PATH, "r", encoding="utf-8") as fp:
        for i, line in enumerate(fp):
            w = line.strip().lower()
            if w and w not in rank:
                rank[w] = i + 1
    return rank


def build_words():
    rank = load_freq()
    words = {}          # code(lower) -> (display, weight)
    for path in EN_DICTS:
        for line in read_dict_body(path):
            fields = line.split("\t")
            if not fields:
                continue
            text = fields[0].strip()
            if not WORD_RE.match(text):
                continue
            code = text.lower()
            # 词频权重：越常用越大；没进词频表的多为专有名词/技术词，给个中等底分
            r = rank.get(code)
            weight = (10000 - r) if r and r < 10000 else 300
            # 专有名词（GitHub / iPhone / PyPI）：词库里带大写，说明是精挑过的词，抬一档
            if text != text.lower():
                weight += 3000
            old = words.get(code)
            if old is None or weight > old[1] or (weight == old[1] and text == text.lower() and old[0] != old[0].lower()):
                # 词频更高的胜出；同权时优先保留带大小写的写法（GitHub / iPhone）
                if old is None or weight > old[1] or (weight == old[1] and old[0] == old[0].lower()):
                    words[code] = (text, weight)
    return words


def build_syllables():
    syls = set()
    for line in read_dict_body(SYL_SRC):
        fields = line.split("\t")
        if len(fields) < 2:
            continue
        s = fields[1].strip()
        if SYL_RE.match(s):
            syls.add(s)
    # 补上 ü 的两种写法：nv / lv / nve / lve
    extra = set()
    for s in syls:
        if s.startswith(("ju", "qu", "xu", "yu")):
            extra.add(s[0] + "v" + s[2:])
        if s.startswith(("nue", "lue")):
            extra.add(s[0] + "ve" + s[3:])
    return sorted(syls | extra)


def write_module(path, header, lines):
    with open(path, "w", encoding="utf-8", newline="\n") as fp:
        fp.write(header)
        fp.write("return [[\n")
        for line in lines:
            fp.write(line)
            fp.write("\n")
        fp.write("]]\n")


def main(argv=None):
    parser = argparse.ArgumentParser(description="生成中英混输方案所需的 Lua 数据模块")
    parser.add_argument("--check", action="store_true", help="只打印统计，不写文件")
    parser.add_argument("--max-words", type=int, default=0,
                        help="英文词表只保留权重最高的前 N 个；0 = 全留。"
                             "注意：librime-lua 每键都会重新加载数据文件，体积直接决定按键延迟"
                             "（实测约 3ms / 100KB）")
    args = parser.parse_args(argv)

    words = build_words()
    syls = build_syllables()

    if not words:
        raise SystemExit("没有从 en_dicts/*.dict.yaml 解析到英文单词，请确认文件存在。")

    print("英文单词：%d 条（含大小写写法）" % len(words))
    print("拼音音节：%d 个" % len(syls))
    print("样例：%s" % "、".join(list(words.values())[i][0] for i in range(min(8, len(words)))))

    if args.max_words and len(words) > args.max_words:
        top = sorted(words.items(), key=lambda kv: (-kv[1][1], kv[0]))[: args.max_words]
        words = dict(top)
        print("按 --max-words 裁剪：保留权重前 %d 条" % len(words))

    if args.check:
        return 0

    # 按 权重降序 → 编码升序，保证生成结果稳定
    ordered = sorted(words.items(), key=lambda kv: (-kv[1][1], kv[0]))
    lines = ["%s\t%s\t%d" % (code, disp, weight) for code, (disp, weight) in ordered]
    write_module(OUT_WORDS,
                 "-- 自动生成：tools/make_mixed_data.py，请勿手改\n"
                 "-- 格式：小写编码<TAB>显示文本<TAB>词频权重\n",
                 lines)
    write_module(OUT_SYL,
                 "-- 自动生成：tools/make_mixed_data.py，请勿手改\n"
                 "-- 拼音音节表（含 ü 的 v 写法），用于判断「输入像不像拼音」\n",
                 [" ".join(syls)])

    # ---- 英文词库：给 leafysnap 挂一个独立的 script_translator ----
    # 词典的「编码」就是单词本身，prism 里因此只有英文词。
    # 打 meetingyaodue 时，它能匹配出「meeting」这个前缀重音，
    # 生成一个只覆盖前 7 个字母的候选 —— 选中就上屏 meeting，后面的继续打。
    dict_lines = []
    for code, (disp, weight) in ordered:
        dict_lines.append("%s\t%s\t%d" % (disp, code, weight * 30))
    with open(OUT_DICT, "w", encoding="utf-8", newline="\n") as fp:
        fp.write("# Rime dictionary\n# encoding: utf-8\n#\n"
                 "# 自动生成：tools/make_mixed_data.py，请勿手改\n"
                 "# 英文单词词库：text 是单词本身，code 也是单词本身\n"
                 "---\nname: enword\nversion: \"%s\"\nsort: by_weight\n"
                 "columns:\n  - text\n  - code\n  - weight\n...\n\n"
                 % datetime.date.today().isoformat())
        fp.write("\n".join(dict_lines))
        fp.write("\n")

    with open(OUT_WORDS, "rb") as fp:
        n1 = len(fp.read())
    print("\n已写入：")
    print("  %s  (%.0f KB)" % (OUT_WORDS, n1 / 1024))
    print("  %s" % OUT_SYL)
    print("  %s  (%d 条)" % (OUT_DICT, len(dict_lines)))
    return 0


if __name__ == "__main__":
    sys.exit(main())


