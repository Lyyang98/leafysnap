#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
生成中文手误纠错索引（lua/zh_typo_index.lua）
=============================================

给 lua/zh_typo.lua 用：拼音 → 常用词。用户在拼音里多打/少打/按错键/打反时，
过滤器把正确词补回来。

索引来源：雾凇主词库（cn_dicts/*.dict.yaml）里带拼音的词条，按权重取最常用的那批。
          只收纯汉字、2~6 个音节、权重达标的词。

用法：
    python tools/make_zh_typo_index.py
    python tools/make_zh_typo_index.py --limit 80000 --min-weight 3000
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
CN_DICTS = os.path.join(ROOT, "cn_dicts")
OUT = os.path.join(ROOT, "lua", "zh_typo_index.lua")

SOURCES = ["8105", "base", "ext", "tencent", "others"]
HANZI = re.compile(r"^[\u4e00-\u9fff]{2,8}$")
SYLLABLE = re.compile(r"^[a-z]+$")
MAX_PER_KEY = 2          # 同一个拼音最多留几个词（纠错候选不要太多）


def read_entries(path):
    started = False
    with open(path, "r", encoding="utf-8", errors="replace") as fp:
        for line in fp:
            if not started:
                if line.strip() == "...":
                    started = True
                continue
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 2:
                continue
            text = parts[0].strip()
            code = parts[1].strip().lower()
            weight = 0
            if len(parts) > 2:
                try:
                    weight = int(float(parts[2]))
                except ValueError:
                    weight = 0
            yield text, code, weight


def main(argv=None):
    ap = argparse.ArgumentParser(description="生成中文手误纠错索引")
    ap.add_argument("--limit", type=int, default=60000, help="索引里最多保留多少个词")
    ap.add_argument("--min-weight", type=int, default=3000, help="词频门槛")
    ap.add_argument("--out", default=OUT)
    args = ap.parse_args(argv)

    best = {}      # flat_code -> list of (weight, text, code)
    total = 0
    for name in SOURCES:
        path = os.path.join(CN_DICTS, name + ".dict.yaml")
        if not os.path.exists(path):
            print("  跳过（不存在）：%s" % path)
            continue
        n = 0
        for text, code, weight in read_entries(path):
            total += 1
            if weight < args.min_weight:
                continue
            if not HANZI.match(text):
                continue
            parts = code.split()
            if not (2 <= len(parts) <= 6):
                continue
            if not all(SYLLABLE.match(p) for p in parts):
                continue
            flat = "".join(parts)
            if len(flat) < 5:
                continue
            slot = best.setdefault(flat, [])
            slot.append((weight, text, code))
            n += 1
        print("  %-10s 收 %d 条候选" % (name, n))

    # 每个拼音键只留权重最高的几个，并且只保留总体最常用的一批
    picked = []
    for flat, items in best.items():
        items.sort(reverse=True)
        seen = set()
        kept = []
        for weight, text, code in items:
            if text in seen:
                continue
            seen.add(text)
            kept.append((weight, text, code))
            if len(kept) >= MAX_PER_KEY:
                break
        for item in kept:
            picked.append((item[0], flat, item[1], item[2]))

    picked.sort(reverse=True)
    picked = picked[: args.limit]

    lines = [
        "-- 中文手误纠错索引（自动生成，勿手改）",
        "-- 生成：python tools/make_zh_typo_index.py",
        "-- 来源：雾凇主词库 cn_dicts/*.dict.yaml 里带拼音的词条",
        "-- 格式：拼音|词|编码|权重",
        "return [[",
    ]
    for weight, flat, text, code in picked:
        lines.append("%s|%s|%s|%d" % (flat, text, code, weight))
    lines.append("]]")

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w", encoding="utf-8", newline="\n") as fp:
        fp.write("\n".join(lines) + "\n")

    size = os.path.getsize(args.out) / 1024
    print("\n扫描词条 %d，生成索引 %d 条（%.0f KB）→ %s"
          % (total, len(picked), size, os.path.relpath(args.out, ROOT)))
    print("样例：")
    for line in lines[5:10]:
        print("   ", line)
    return 0


if __name__ == "__main__":
    sys.exit(main())
