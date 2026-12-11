#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
从 Data Dragon 官方数据生成英雄联盟词表
=======================================

数据来源：Riot 官方 Data Dragon
  https://ddragon.leagueoflegends.com/api/versions.json
  https://ddragon.leagueoflegends.com/cdn/<ver>/data/zh_CN/champion.json
  https://ddragon.leagueoflegends.com/cdn/<ver>/data/en_US/champion.json
  https://ddragon.leagueoflegends.com/cdn/<ver>/data/zh_CN/item.json

原始 JSON 存在 data/lol/ 下（champion_zh.json / champion_en.json / item_zh.json），
本脚本把它们转成 domain_dicts/sources/ 下的词表：

  lol_champions.txt   中文英雄名 + 中文称号（自动注音，权重写在行内）
  lol_items.txt       中文装备名
  lol_en.txt          英文英雄名（带编码，整列一致）

用法：python tools/make_lol_sources.py
"""

import json
import os
import re
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

TOOLS = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(TOOLS)
DATA = os.path.join(ROOT, "data", "lol")
OUT = os.path.join(ROOT, "domain_dicts", "sources")

# 中文名里容易注错音的字，给个提醒（不改内容，只是打印出来供人工核对）
TRICKY = re.compile(r"[乐长重曾解单将为都率曲数更相传济尉盖塞佛莫奇区朝露藏]")

# 只保留能用来自动注音的名字：或全是汉字，或全是字母数字。
# （汉字混字母的名字，引擎没法从字表自动注音，会直接丢弃）
CHAMP_WEIGHT = 30000
TITLE_WEIGHT = 450
ITEM_WEIGHT = 420

ANNOTATABLE = re.compile(r"^(?:[\u3400-\u9fff]+|[A-Za-z0-9]+)$")


def clean_name(s):
    """去掉间隔号等会被引擎拒绝自动注音的字符"""
    s = s.replace("·", "").replace("•", "")
    s = re.sub(r"\s+", "", s)
    return s.strip()


def load(name):
    with open(os.path.join(DATA, name), "r", encoding="utf-8") as fp:
        return json.load(fp)


def main(argv=None):
    global CHAMP_WEIGHT, TITLE_WEIGHT, ITEM_WEIGHT
    import argparse
    ap = argparse.ArgumentParser(description="从 Data Dragon 生成英雄联盟词表")
    ap.add_argument("--champ-weight", type=int, default=CHAMP_WEIGHT, help="英雄名权重")
    ap.add_argument("--title-weight", type=int, default=TITLE_WEIGHT, help="称号权重")
    ap.add_argument("--item-weight", type=int, default=ITEM_WEIGHT, help="装备权重")
    a = ap.parse_args(argv)
    CHAMP_WEIGHT, TITLE_WEIGHT, ITEM_WEIGHT = a.champ_weight, a.title_weight, a.item_weight
    zh = load("champion_zh.json")["data"]
    en = load("champion_en.json")["data"]
    items = load("item_zh.json")["data"]

    # ---- 中文：英雄名 + 称号 ----
    names, titles = [], []
    for key, v in zh.items():
        name, title = clean_name(v["name"]), clean_name(v["title"])
        # Data Dragon 的 zh_CN 里 name 是称号（暗裔剑魔），title 是英雄名（亚托克斯）
        if title and ANNOTATABLE.match(title) and title not in names:
            names.append(title)
        if name and ANNOTATABLE.match(name) and name not in titles:
            titles.append(name)

    champs_path = os.path.join(OUT, "lol_champions.txt")
    with open(champs_path, "w", encoding="utf-8", newline="\n") as fp:
        fp.write("# 英雄联盟 · 英雄名与称号（来源：Riot Data Dragon zh_CN）\n")
        fp.write("# 格式：词|权重\n\n")
        fp.write("## 英雄名\n")
        for t in names:
            fp.write("%s|%d\n" % (t, CHAMP_WEIGHT))
        fp.write("\n## 称号\n")
        for t in titles:
            fp.write("%s|%d\n" % (t, TITLE_WEIGHT))

    # ---- 中文：装备 ----
    seen, item_lines = set(), []
    dropped_items = []
    for iid, v in items.items():
        name = (v.get("name") or "").strip()
        if not name or name in seen:
            continue
        seen.add(name)
        # 装备名里常有 HTML 标记、空格、下划线、括号等，引擎没法自动注音，直接跳过
        if not ANNOTATABLE.match(name) or len(name) < 2:
            dropped_items.append(name)
            continue
        item_lines.append(name)

    items_path = os.path.join(OUT, "lol_items.txt")
    with open(items_path, "w", encoding="utf-8", newline="\n") as fp:
        fp.write("# 英雄联盟 · 装备名（来源：Riot Data Dragon zh_CN item.json）\n")
        fp.write("# 格式：词|权重（装备名多为通用词，权重压低避免干扰日常输入）\n\n")
        for name in item_lines:
            fp.write("%s|%d\n" % (name, ITEM_WEIGHT))

    # ---- 英文：英雄名（编码 = 小写名字）----
    en_path = os.path.join(OUT, "lol_en.txt")
    with open(en_path, "w", encoding="utf-8", newline="\n") as fp:
        fp.write("# 英雄联盟 · 英文英雄名（来源：Riot Data Dragon en_US）\n")
        fp.write("# 格式：词|编码|权重  →  打 annie 出 Annie\n\n")
        for key in sorted(en):
            v = en[key]
            name = (v.get("name") or "").strip()
            if not name:
                continue
            # 编码里不能有空格或标点（Dr. Mundo → drmundo、Nunu & Willump → nunuwillump）
            code = re.sub(r"[^a-z0-9]", "", name.lower())
            if not code:
                continue
            fp.write("%s|%s|750\n" % (name, code))

    tricky = [t for t in names if TRICKY.search(t)]
    print("英雄名 %d 条、称号 %d 条 → %s" % (len(names), len(titles), champs_path))
    print("装备 %d 条（跳过 %d 条含标点/标记的）→ %s"
          % (len(item_lines), len(dropped_items), items_path))
    print("英文英雄 %d 条 → %s" % (len(en), en_path))
    if dropped_items:
        print("\n跳过的装备名（含特殊字符，无法自动注音）：%s" % "、".join(dropped_items))
    if tricky:
        print("\n含多音字、建议部署后抽查读音的：%s" % "、".join(tricky))
    return 0


if __name__ == "__main__":
    sys.exit(main())




