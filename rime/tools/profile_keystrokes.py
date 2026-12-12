#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
按键延迟剖析（profile_keystrokes.py）
====================================

在**隔离的用户目录**里跑引擎（不碰正在运行的 WeaselServer，也就没有 leveldb 锁竞争），
逐键测量耗时，并通过「临时删掉某个 filter」来把耗时归到具体部件上。

    python tools/profile_keystrokes.py                 # 全量对比
    python tools/profile_keystrokes.py --repeat 5      # 多轮取中位数
    python tools/profile_keystrokes.py --keep          # 保留隔离目录

输出：每个配置下的 每键中位数 / P95 / 最大，以及相对「裸引擎」的增量。
"""

import argparse
import os
import re
import shutil
import statistics
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

from test_input import Engine  # noqa: E402

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

SCHEMA = "leafysnap"
INPUTS = ["women", "zhongguo", "jintiann", "gith", "nihaoma",
          "wozaixiangyigeheshidelizi"]

# 要对比的配置：名字 → 要从 filters 里摘掉的 lua 组件
VARIANTS = [
    ("全量（当前配置）", []),
    ("去掉 zh_typo", ["zh_typo"]),
    ("再去掉 en_assist", ["zh_typo", "en_assist"]),
    ("再去掉 corrector", ["zh_typo", "en_assist", "corrector"]),
    ("裸引擎（只留必需 filter）", ["zh_typo", "en_assist", "corrector",
                                   "pin_cand_filter", "long_word_filter",
                                   "reduce_english_filter", "autocap_filter",
                                   "v_filter"]),
]

SKIP_DIRS = {"sync", "build", "_adapt_workspace", "tools", "docs", "data"}


def prepare_workspace(dst):
    """把配置复制到隔离目录（含 build/，不含用户词库）"""
    if os.path.isdir(dst):
        shutil.rmtree(dst, ignore_errors=True)
    os.makedirs(dst, exist_ok=True)
    for name in os.listdir(ROOT):
        src = os.path.join(ROOT, name)
        if os.path.isdir(src):
            if name.endswith(".userdb") or name in SKIP_DIRS and name != "build":
                continue
            shutil.copytree(src, os.path.join(dst, name))
        else:
            shutil.copy2(src, os.path.join(dst, name))


def patch_filters(user_dir, remove):
    """从 build/<schema>.schema.yaml 的 filters 里摘掉指定组件，返回原文件内容"""
    path = os.path.join(user_dir, "build", SCHEMA + ".schema.yaml")
    with open(path, "r", encoding="utf-8") as fp:
        original = fp.read()

    lines = original.split("\n")
    out = []
    for line in lines:
        keep = True
        for comp in remove:
            if re.match(r'^\s*-\s*"?lua_filter@\*%s"?\s*$' % re.escape(comp), line):
                keep = False
                break
        if keep:
            out.append(line)
    with open(path, "w", encoding="utf-8", newline="\n") as fp:
        fp.write("\n".join(out))
    return original


def restore_filters(user_dir, original):
    path = os.path.join(user_dir, "build", SCHEMA + ".schema.yaml")
    with open(path, "w", encoding="utf-8", newline="\n") as fp:
        fp.write(original)


def bench(user_dir, repeat):
    """逐键计时，返回 (每键耗时列表, 首键耗时, 初始化耗时)"""
    t0 = time.perf_counter()
    engine = Engine(user_dir=user_dir)
    init_ms = (time.perf_counter() - t0) * 1000

    first_key_ms = None
    per_key = []
    for _ in range(repeat):
        for keys in INPUTS:
            sid = engine.session(SCHEMA)
            for ch in keys:
                t = time.perf_counter()
                engine.type(sid, ch)
                dt = (time.perf_counter() - t) * 1000
                if first_key_ms is None:
                    first_key_ms = dt
                per_key.append(dt)
            engine.destroy(sid)
    engine.finalize()
    return per_key, first_key_ms, init_ms


def main(argv=None):
    ap = argparse.ArgumentParser(description="按键延迟剖析")
    ap.add_argument("--repeat", type=int, default=3, help="每个输入重复几轮")
    ap.add_argument("--keep", action="store_true", help="保留隔离目录")
    args = ap.parse_args(argv)

    dst = os.path.join(ROOT, "_perf_workspace")
    print("准备隔离目录（含 build/，不含用户词库）…")
    prepare_workspace(dst)
    print("完成：%s\n" % dst)

    results = []
    for name, remove in VARIANTS:
        orig = patch_filters(dst, remove)
        try:
            per_key, first_key, init_ms = bench(dst, args.repeat)
        finally:
            restore_filters(dst, orig)

        per_key.sort()
        med = statistics.median(per_key)
        p95 = per_key[int(len(per_key) * 0.95)] if len(per_key) > 1 else med
        results.append({
            "name": name, "med": med, "p95": p95, "max": per_key[-1],
            "first": first_key, "init": init_ms, "n": len(per_key),
        })
        print("%-26s 中位 %6.2f ms   P95 %6.2f ms   最大 %6.1f ms   首键 %6.1f ms   初始化 %5.0f ms"
              % (name, med, p95, per_key[-1], first_key, init_ms))

    print("\n相对「裸引擎」的增量（每键）：")
    base = next(r for r in results if r["name"].startswith("裸引擎"))
    for r in results:
        if r is base:
            continue
        print("  %-26s +%6.2f ms" % (r["name"], r["med"] - base["med"]))

    if not args.keep:
        shutil.rmtree(dst, ignore_errors=True)
    else:
        print("\n隔离目录保留：%s" % dst)
    return 0


if __name__ == "__main__":
    sys.exit(main())
