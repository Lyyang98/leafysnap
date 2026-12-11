#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
用开源词库生成领域词表（THUOCL）
================================

数据来源：THUOCL（清华大学开放中文词库, THU Open Chinese Lexicon）
  https://github.com/thunlp/THUOCL
  许可证：MIT License (Copyright (c) 2018 THUNLP)
  引用要求：韩世依 等. THUOCL：清华大学开放中文词库. 2016.

原始文件存在 data/thuocl/THUOCL_<类别>.txt，每行 `词<TAB>词频`。

本脚本做两件必要的事：

1. **与主词库去重**：THUOCL 里混有大量通用词（精神、医院、检查…），
   这些雾凇主词库本来就有，重复挂进来只会互相抢权重、干扰日常输入。
   这里把所有已存在于 cn_dicts 的词剔除，只留下真正「领域新增」的词。

2. **把词频折算成有界权重**：THUOCL 的词频是网页标签频次（可到 60 万），
   和雾凇词库的权重量纲完全不同，直接搬会让领域词压过常用词。
   这里用 sqrt 压缩到 200~1000 区间：进不了第一页但同码时能浮上来。

用法：
    python tools/make_oss_dicts.py                 # 生成全部
    python tools/make_oss_dicts.py --only IT medical
    python tools/make_oss_dicts.py --dry-run       # 只统计，不写文件
"""

import argparse
import re
import math
import os
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
THUOCL_DIR = os.path.join(ROOT, "data", "thuocl")
OUT_DIR = os.path.join(ROOT, "domain_dicts", "sources")
CN_DICTS = os.path.join(ROOT, "cn_dicts")

# THUOCL 类别 → (输出词库名, 中文说明)
CATEGORIES = {
    "IT": ("thuocl_it", "信息技术（含人工智能基础词）"),
    "medical": ("thuocl_medical", "医学/健康"),
    "caijing": ("thuocl_caijing", "财经/金融"),
    "law": ("thuocl_law", "法律"),
}

W_MIN, W_MAX = 200, 1000


def load_main_words():
    """主词库里已有的词（用来去重）＋已有的单字（用来判断能不能自动注音）"""
    words, chars = set(), set()
    for name in ("8105", "base", "ext", "tencent", "others"):
        path = os.path.join(CN_DICTS, name + ".dict.yaml")
        if not os.path.exists(path):
            continue
        started = False
        with open(path, "r", encoding="utf-8", errors="replace") as fp:
            for line in fp:
                if not started:
                    if line.strip() == "...":
                        started = True
                    continue
                if not line.strip() or line.lstrip().startswith("#"):
                    continue
                w = line.split("\t")[0].strip()
                if w:
                    words.add(w)
                    if len(w) == 1:
                        chars.add(w)
        print("  读了 %-12s 累计 %d 个已知词、%d 个单字" % (name, len(words), len(chars)))
    return words, chars


def load_thuocl(cat):
    path = os.path.join(THUOCL_DIR, "THUOCL_%s.txt" % cat)
    if not os.path.exists(path):
        return []
    rows = []
    with open(path, "r", encoding="utf-8", errors="replace") as fp:
        for line in fp:
            line = line.strip()
            if not line:
                continue
            parts = line.replace(" \t", "\t").split("\t")
            word = parts[0].strip()
            freq = 0
            if len(parts) > 1:
                try:
                    freq = int(float(parts[1].strip()))
                except ValueError:
                    freq = 0
            if word and "\t" not in word:
                rows.append((word, freq))
    return rows


def to_weight(freq):
    """词频 → 有界权重（sqrt 压缩）"""
    if freq <= 0:
        return W_MIN
    w = W_MIN + int(math.sqrt(freq) * 1.0)
    return max(W_MIN, min(W_MAX, w))


def main(argv=None):
    ap = argparse.ArgumentParser(description="从 THUOCL 生成领域词表")
    ap.add_argument("--only", nargs="*", default=None, help="只处理这些类别")
    ap.add_argument("--dry-run", action="store_true", help="只统计，不写文件")
    ap.add_argument("--keep-common", action="store_true",
                    help="不跟主词库去重（不推荐，会干扰日常输入）")
    args = ap.parse_args(argv)

    cats = list(CATEGORIES)
    if args.only:
        cats = [c for c in cats if c in args.only]
        if not cats:
            raise SystemExit("--only 只支持：%s" % "、".join(CATEGORIES))

    known, chars = (set(), set()) if args.keep_common else load_main_words()
    hanzi = re.compile(r"^[\u4e00-\u9fff]{2,12}$")

    print()
    total_out = 0
    for cat in cats:
        name, desc = CATEGORIES[cat]
        rows = load_thuocl(cat)
        if not rows:
            print("！缺少 data/thuocl/THUOCL_%s.txt，跳过" % cat)
            continue
        kept, dropped, bad = [], 0, 0
        seen = set()
        for word, freq in rows:
            if word in seen:
                continue
            seen.add(word)
            # 只保留纯汉字，且每个字都在主字表里（否则引擎没法自动注音）
            if not hanzi.match(word) or any(c not in chars for c in word):
                bad += 1
                continue
            if word in known:
                dropped += 1
                continue
            kept.append((word, to_weight(freq)))

        out_path = os.path.join(OUT_DIR, name + ".txt")
        if not args.dry_run:
            os.makedirs(OUT_DIR, exist_ok=True)
            with open(out_path, "w", encoding="utf-8", newline="\n") as fp:
                fp.write("# 来源：THUOCL（清华大学开放中文词库）https://github.com/thunlp/THUOCL\n")
                fp.write("# 许可证：MIT License (c) 2018 THUNLP\n")
                fp.write("# 引用：韩世依 等. THUOCL：清华大学开放中文词库. 2016.\n")
                fp.write("# 说明：已与雾凇主词库去重；词频经 sqrt 压缩到 %d~%d\n" % (W_MIN, W_MAX))
                fp.write("# 类别：%s（%s）\n" % (cat, desc))
                fp.write("# 格式：词|权重\n\n")
                for word, weight in kept:
                    fp.write("%s|%d\n" % (word, weight))
        print("%-10s 原始 %6d → 可用 %6d（主词库已有 %d、含生僻字/混排 %d）→ %s"
              % (cat, len(rows), len(kept), dropped, bad, os.path.basename(out_path)))
        total_out += len(kept)

    print("\n合计写入 %d 条%s" % (total_out, "（dry-run 未写）" if args.dry_run else ""))
    print("下一步：")
    for cat in cats:
        name, desc = CATEGORIES[cat]
        print('  python tools\\import_dict.py import domain_dicts\\sources\\%s.txt --name %s --title "%s"'
              % (name, name.replace("thuocl_", ""), desc))
    return 0


if __name__ == "__main__":
    sys.exit(main())

