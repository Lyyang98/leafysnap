#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
用户词频自适应验证
==================

实测「输入法会不会根据你过去的选择调整候选顺序」。

做法：复制一份配置到临时目录（不碰你正在用的用户词库），
在隔离环境里对同一个编码反复选某个非首选候选，然后看它有没有被提前。

用法：
    python tools/test_adapt.py                  # 默认测 shi / 使
    python tools/test_adapt.py --code shiyan    # 换一个编码
    python tools/test_adapt.py --code shi --target 使 --times 8
    python tools/test_adapt.py --keep           # 保留临时目录，方便自己翻看

结论含义：
    「位置」是候选在当前页里的序号（从 1 起）。
    如果重复选择后位置明显前移，就说明用户词库在起作用。
"""

import argparse
import os
import shutil
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

from test_input import Engine  # noqa: E402

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

# 部署产物 + 运行时要读的东西
COPY_FILES = ["build", "lua", "opencc", "data"]
COPY_GLOBS = [".yaml", ".txt", ".db"]


def prepare_workspace(keep=False):
    # 放在 Rime 目录下：沙盒只允许写工作区，系统临时目录写不了
    tmp = os.path.join(ROOT, "_adapt_workspace")
    shutil.rmtree(tmp, ignore_errors=True)
    os.makedirs(tmp, exist_ok=True)
    for name in os.listdir(ROOT):
        src = os.path.join(ROOT, name)
        if os.path.isdir(src):
            if name in COPY_FILES:
                shutil.copytree(src, os.path.join(tmp, name))
        elif any(name.endswith(g) for g in COPY_GLOBS):
            shutil.copy2(src, os.path.join(tmp, name))
    return tmp


def candidates(engine, sid, code):
    engine.type(sid, code)
    ctx = engine.context(sid) or {}
    return ctx.get("cands", [])


def main(argv=None):
    parser = argparse.ArgumentParser(description="验证用户词频自适应（隔离环境）")
    parser.add_argument("--code", default="shi", help="测试用的编码")
    parser.add_argument("--target", default="", help="想被提前的候选，默认取第 4 个")
    parser.add_argument("--times", type=int, default=8, help="重复选择次数")
    parser.add_argument("--schema", default="leafysnap")
    parser.add_argument("--keep", action="store_true", help="保留临时目录")
    args = parser.parse_args(argv)

    tmp = prepare_workspace(args.keep)
    print("隔离工作目录：%s" % tmp)

    try:
        engine = Engine(user_dir=tmp)

        # 1) 基线：第一次输入这个编码时的候选顺序
        sid = engine.session(args.schema)
        base = candidates(engine, sid, args.code)
        engine.destroy(sid)
        if not base:
            raise SystemExit("编码 %r 没有候选，检查一下方案是否部署正常。" % args.code)

        target = args.target or base[min(3, len(base) - 1)]
        pos_before = base.index(target) + 1 if target in base else None
        print("\n基线（从未选过）：")
        for i, c in enumerate(base[:8]):
            print("   %d. %s" % (i + 1, c))
        print("   → 目标候选 %r 在第 %s 位" % (target, pos_before))

        # 2) 反复选中它
        print("\n连续选中 %r 共 %d 次 …" % (target, args.times))
        picked = 0
        for _ in range(args.times):
            sid = engine.session(args.schema)
            cands = candidates(engine, sid, args.code)
            if target not in cands:
                print("   跳过：候选里没有 %r" % target)
                engine.destroy(sid)
                continue
            engine.type(sid, str(cands.index(target) + 1))
            text = engine.commit(sid)
            if text:
                picked += 1
            engine.destroy(sid)
        print("   实际选中 %d 次" % picked)

        # 3) 再看一次顺序
        sid = engine.session(args.schema)
        after = candidates(engine, sid, args.code)
        engine.destroy(sid)
        pos_after = after.index(target) + 1 if target in after else None
        print("\n学完之后：")
        for i, c in enumerate(after[:8]):
            print("   %d. %s" % (i + 1, c))

        engine.finalize()

        print("\n" + "=" * 52)
        if pos_before is None or pos_after is None:
            print("结论：%r 在候选里消失了，无法比较（可能被写进了别的条目）" % target)
            return 1
        if pos_after < pos_before:
            print("结论：会自适应 —— %r 从第 %d 位前移到第 %d 位"
                  % (target, pos_before, pos_after))
            return 0
        if pos_after == pos_before:
            print("结论：没有变化 —— %r 仍在第 %d 位" % (target, pos_before))
            return 1
        print("结论：反而后移（%d → %d）" % (pos_before, pos_after))
        return 1
    finally:
        if args.keep:
            print("\n临时目录保留了：%s" % tmp)
        else:
            shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())

