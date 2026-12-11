#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
词库查看工具
============

看清当前输入法里到底有哪些词库、各有多少词、某个词在哪、以及你「学」会了哪些词。

    python tools/dict_info.py list                 # 所有词库一览
    python tools/dict_info.py list --detail        # 顺带列出每个词库前几个词
    python tools/dict_info.py search 内存泄漏       # 按词搜（词里含这个字串）
    python tools/dict_info.py search neicun        # 按编码搜（拼音/英文）
    python tools/dict_info.py export cn_dicts/base --out base.txt
    python tools/dict_info.py user                 # 用户词库（学到的词）在哪、怎么看

留意两点：
  * 源词库是 .dict.yaml（可直接读、可改）；build/ 下的 .bin 是编译产物（二进制，别手改）。
  * 真正生效的权重还叠加了「用户词库」的学习结果，那个是 leveldb，用 --user 说明的方式导出。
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
BUILD = os.path.join(ROOT, "build")
MAIN_DICT = os.path.join(ROOT, "rime_ice.dict.yaml")
SKIP_DIRS = {"build", "sync", "_backup-2026-12-11", "_adapt_workspace", "tools", "docs", "data"}

CJK = re.compile(r"[\u3400-\u9fff]")
ASCII_CODE = re.compile(r"^[A-Za-z0-9'\-. ]+$")


# --------------------------------------------------------------------------
def read_dict(path):
    """返回 (header dict, entries[(text, code, weight)], raw_lines)"""
    header, entries, body_lines = {}, [], []
    in_body = False
    with open(path, "r", encoding="utf-8", errors="replace") as fp:
        for line in fp:
            line = line.rstrip("\r\n")
            if not in_body:
                if line.strip() == "...":
                    in_body = True
                    continue
                if line.strip() == "---":
                    continue
                m = re.match(r"^\s*([a-zA-Z_]+):\s*(.*)$", line)
                if m:
                    header[m.group(1)] = m.group(2).strip().strip('"')
                continue
            body_lines.append(line)
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            fields = line.split("\t")
            text = fields[0].strip()
            if not text:
                continue
            code = fields[1].strip() if len(fields) > 1 else ""
            weight = None
            if len(fields) > 2:
                try:
                    weight = float(fields[2])
                except ValueError:
                    weight = None
            elif code.isdigit():
                weight = float(code)
                code = ""
            entries.append((text, code, weight))
    return header, entries, body_lines


def find_dicts():
    """扫描用户目录下所有 .dict.yaml（跳过备份/工具目录）"""
    out = []
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS and not d.endswith(".userdb")]
        for name in filenames:
            if name.endswith(".dict.yaml"):
                out.append(os.path.join(dirpath, name))
    return sorted(out)


def import_tables_of(path):
    """读某个 .dict.yaml 的 import_tables 列表"""
    items, in_imports = [], False
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fp:
            for line in fp:
                stripped = line.strip()
                if stripped.startswith("import_tables:"):
                    in_imports = True
                    continue
                if in_imports:
                    if stripped.startswith("- "):
                        item = stripped[2:].split("#")[0].strip()
                        if item:
                            items.append(item)
                    elif stripped and not stripped.startswith("#"):
                        break
    except OSError:
        pass
    return items


def collect_references():
    """谁引用了哪个词库：dict 的 import_tables + schema 的 dictionary/user_dict"""
    refs = {}

    def add(key, who):
        k = key.strip().lower()
        if k:
            refs.setdefault(k, [])
            if who not in refs[k]:
                refs[k].append(who)

    for path in find_dicts():
        for table in import_tables_of(path):
            add(table, "%s 导入" % rel(path))
            add(table.split("/")[-1], "%s 导入" % rel(path))

    for name in active_schemas():
        p = os.path.join(ROOT, name)
        if not os.path.exists(p):
            continue
        try:
            with open(p, "r", encoding="utf-8", errors="replace") as fp:
                for line in fp:
                    m = re.match(r'^\s*(dictionary|user_dict):\s*"?([\w./\-\u4e00-\u9fff]+)"?', line)
                    if m and m.group(2).strip():
                        add(m.group(2), name.replace(".schema.yaml", ""))
        except OSError:
            pass
    return refs


def compiled_entry_count():
    """从最近几次部署日志里取「去重后编译进表的词条数」"""
    import glob
    logs = sorted(glob.glob(os.path.join(os.environ.get("TEMP", "."), "rime.weasel",
                                         "*.INFO.*.log")),
                  key=os.path.getmtime, reverse=True)[:40]
    for log in logs:
        last = None
        try:
            with open(log, "r", encoding="utf-8", errors="replace") as fp:
                for line in fp:
                    m = re.search(r"num of entries to encode:\s*(\d+)", line)
                    if m and int(m.group(1)) > 1000:
                        last = int(m.group(1))
        except OSError:
            continue
        if last:
            return last
    return None


def active_schemas():
    """当前方案列表里的 schema（从 build/default.yaml 读，读不到就全收）"""
    path = os.path.join(BUILD, "default.yaml")
    if os.path.exists(path):
        names, in_list = [], False
        with open(path, "r", encoding="utf-8", errors="replace") as fp:
            for line in fp:
                if re.match(r"^schema_list:", line):
                    in_list = True
                    continue
                if in_list:
                    m = re.match(r'^\s*-\s*schema:\s*"?(\w+)"?', line)
                    if m:
                        names.append(m.group(1) + ".schema.yaml")
                    elif line.strip() and not line.startswith(" "):
                        break
        if names:
            return names
    return [n for n in os.listdir(ROOT) if n.endswith(".schema.yaml")]


def mounted_tables():
    """从 rime_ice.dict.yaml 的 import_tables 读挂载顺序"""
    if not os.path.exists(MAIN_DICT):
        return []
    mounted, in_imports = [], False
    with open(MAIN_DICT, "r", encoding="utf-8") as fp:
        for line in fp:
            stripped = line.strip()
            if stripped.startswith("import_tables:"):
                in_imports = True
                continue
            if in_imports:
                if stripped.startswith("- "):
                    item = stripped[2:].split("#")[0].strip()
                    if item:
                        mounted.append(item)
                elif stripped and not stripped.startswith("#"):
                    break
    return mounted


def dwidth(s):
    # 中文按 2 列宽算，避免表格错位
    w = 0
    for ch in s:
        w += 2 if ord(ch) > 0x2E7F else 1
    return w


def pad(s, width):
    s = str(s)
    return s + " " * max(0, width - dwidth(s))


def rel(path):
    return os.path.relpath(path, ROOT).replace("\\", "/")


def table_name(path):
    return rel(path)[: -len(".dict.yaml")]


# --------------------------------------------------------------------------
def cmd_list(args):
    refs = collect_references()
    main_tables = [t.lower() for t in import_tables_of(MAIN_DICT)]
    dicts = find_dicts()

    main_group, other_group = [], []
    for path in dicts:
        name = table_name(path)
        header, entries, _ = read_dict(path)
        if os.path.abspath(path) == os.path.abspath(MAIN_DICT):
            continue
        group = main_group if (name.lower() in main_tables
                               or header.get("name", "").lower() in
                               {t.split("/")[-1] for t in main_tables}) else other_group
        r = refs.get(name.lower()) or refs.get(header.get("name", "").lower()) or []
        group.append((name, len(entries), os.path.getsize(path), "、".join(r) or "（没用上）"))

    def show(group, title):
        print("\n%s" % title)
        print(pad("词库文件", 30) + pad("词条数", 10) + pad("大小", 11) + "被谁用")
        print("-" * 92)
        total = 0
        for name, cnt, size, who in group:
            total += cnt
            print(pad(name, 30) + pad(cnt, 10) +
                  pad("%.0f KB" % (size / 1024) if size < 1024 * 1024
                      else "%.1f MB" % (size / 1024 / 1024), 11) + who)
        return total

    print("当前输入法里的词库（靠前的同码词权重优先）")
    cn_total = show(main_group, "【中文主词库】由 rime_ice.dict.yaml 的 import_tables 汇总")
    other_total = show(other_group, "【其它词库】英文 / 英文单词 / 部件拆字等")

    compiled = compiled_entry_count()
    print("\n" + "-" * 92)
    print("中文主词库源词条 %d 条；去重编译进词条表的是 %s 条"
          % (cn_total, compiled if compiled else "见部署日志"))
    print("其它词库源词条 %d 条（英文 2 万 + 英文单词 2.2 万 + 部件拆字 13 万等）" % other_total)

    print("\n【其它词表】不是 .dict.yaml，但也是词库的一部分")
    for name, desc in (("custom_phrase.txt", "自定义短语（置顶，编码任意）"),
                       ("en_dicts/cn_en.txt", "中英混输词库（GitHub/iPhone 这类）")):
        p = os.path.join(ROOT, name.replace("/", os.sep))
        if os.path.exists(p):
            n = 0
            with open(p, "r", encoding="utf-8", errors="replace") as fp:
                for line in fp:
                    if line.strip() and not line.lstrip().startswith("#"):
                        n += 1
            print("  %-24s %5d 条   %s" % (name, n, desc))

    print("\n编译产物（引擎实际读的东西，二进制，别手改）")
    if os.path.isdir(BUILD):
        for name in sorted(os.listdir(BUILD)):
            if not name.endswith(".bin"):
                continue
            p = os.path.join(BUILD, name)
            size = os.path.getsize(p) / 1024
            print("  %-30s %8s  %s" % (
                name, "%.0f KB" % size if size < 1024 else "%.1f MB" % (size / 1024),
                "编码索引" if name.endswith(".prism.bin") else
                "反查" if name.endswith(".reverse.bin") else "词条表"))

    print("\n用户词库（你选过的词会自动加权重）")
    for d in sorted(os.listdir(ROOT)):
        if d.endswith(".userdb") and os.path.isdir(os.path.join(ROOT, d)):
            sz = sum(os.path.getsize(os.path.join(ROOT, d, f))
                     for f in os.listdir(os.path.join(ROOT, d)))
            latest = max((os.path.getmtime(os.path.join(ROOT, d, f))
                          for f in os.listdir(os.path.join(ROOT, d))), default=0)
            import datetime
            print("  %-24s %7.1f KB   最近写入 %s" % (
                d, sz / 1024,
                datetime.datetime.fromtimestamp(latest).strftime("%Y-%m-%d %H:%M")))
    return 0


def cmd_search(args):
    q = args.keyword.strip()
    if not q:
        raise SystemExit("给个关键词。中文按「词里包含」，英文按「编码开头」或「词里包含」。\n"
                         "例如：python tools/dict_info.py search 内存")
    is_cjk = bool(CJK.search(q))
    ql = q.lower()

    print("搜索 %r（%s）\n" % (q, "按词匹配" if is_cjk else "按编码/词匹配"))
    hits = 0
    for path in find_dicts():
        header, entries, _ = read_dict(path)
        found = []
        for text, code, weight in entries:
            if is_cjk:
                if q in text:
                    found.append((text, code, weight))
            else:
                if (code and code.replace(" ", "").startswith(ql)) or ql in text.lower():
                    found.append((text, code, weight))
        if not found:
            continue
        print("== %s  （%d 条命中）" % (rel(path), len(found)))
        for text, code, weight in found[: args.limit]:
            print("   %-18s %-24s %s" % (
                text, code, "" if weight is None else "权重 %g" % weight))
        if len(found) > args.limit:
            print("   … 还有 %d 条（用 --limit 调大）" % (len(found) - args.limit))
        hits += len(found)
        print()
    print("共命中 %d 条。" % hits)
    if hits == 0:
        print("提示：英文单词在 enword.dict.yaml / en_dicts/*.dict.yaml；"
              "用户学到的词不在源词库里（见 --user）。")
    return 0


def cmd_export(args):
    target = args.table.replace("\\", "/").lower()
    for path in find_dicts():
        name = table_name(path).lower()
        header, entries, body = read_dict(path)
        if target in (name, header.get("name", "").lower()):
            out = args.out or (os.path.basename(path)[: -len(".dict.yaml")] + ".txt")
            with open(out, "w", encoding="utf-8", newline="\n") as fp:
                for text, code, weight in entries:
                    cols = [text]
                    if code:
                        cols.append(code)
                    if weight is not None:
                        cols.append("%g" % weight)
                    fp.write("\t".join(cols) + "\n")
            print("已导出 %d 条到 %s" % (len(entries), os.path.abspath(out)))
            return 0
    raise SystemExit("没找到词库 %r。先跑 list 看看名字。" % args.table)


def cmd_user(args):
    import datetime
    paths = [d for d in os.listdir(ROOT)
             if d.endswith(".userdb") and os.path.isdir(os.path.join(ROOT, d))]
    if not paths:
        print("还没有用户词库（说明还没选过词，或者被清空了）。")
        return 0
    print("用户词库（记录你选过的词，用来调整候选顺序）\n")
    for d in paths:
        p = os.path.join(ROOT, d)
        sz = sum(os.path.getsize(os.path.join(p, f)) for f in os.listdir(p))
        latest = max((os.path.getmtime(os.path.join(p, f)) for f in os.listdir(p)), default=0)
        print("  %-24s %7.1f KB   最近写入 %s" % (
            d, sz / 1024,
            datetime.datetime.fromtimestamp(latest).strftime("%Y-%m-%d %H:%M")))
    print("""
这是 leveldb 数据库，不能直接用文本编辑器看。注意它和系统词库是两回事：

  * 这里只有「用户词库」——你选过的词、自造的词学到的权重；
  * base / ext / tencent / 8105 / 领域词库 / 英文词库都不在这里，
    它们是 .dict.yaml（源词库），看用法：dict_info.py list / search / export。

查看 / 导出 / 清理的办法：

  1) 图形界面（推荐）
     运行  WeaselDeployer.exe /dict  →  打开「Dictionary Manager」窗口
     左边列出的就是下面这些 *.userdb，可以说：
       Export Text Table  → 把学到的词导成 Rime 词库格式文本，便于查看/编辑
       Import Text Table  → 把 TSV 词表导入用户词库
       Output / Merge Snapshot → 词库快照，用于迁移到另一台机器
     （开始菜单「小狼毫输入法」里也有这个入口）

  2) 清空重来
     先退出输入法（托盘图标 → 退出，确认 WeaselServer.exe 不在了），
     再删掉整个 rime_ice.userdb 文件夹，然后重新启用 / 重新部署。
     删之前建议先备份一份。

  3) 关掉自动学习（不影响已有数据）
     在 leafysnap.custom.yaml / rime_ice.custom.yaml 里写：
       patch:
         "translator/enable_user_dict": false
     然后重新部署。

  4) 为什么有些词库没有 .userdb
     被 import_tables 汇总进主词库的表（base/ext/tencent/8105/领域词库）不单独产生用户词库，
     学习记录统一记在主词库名下（rime_ice）；英文词库和部件拆字则设了
     enable_user_dict: false，本来就不学。
""")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="查看当前 Rime 输入法里的词库",
        formatter_class=argparse.RawDescriptionHelpFormatter, epilog=__doc__)
    sub = parser.add_subparsers(dest="cmd")

    p_list = sub.add_parser("list", help="词库一览")
    p_list.add_argument("--detail", action="store_true", help="顺带列出每个词库的前几个词")
    p_list.set_defaults(func=cmd_list)

    p_search = sub.add_parser("search", help="搜词 / 搜编码")
    p_search.add_argument("keyword")
    p_search.add_argument("--limit", type=int, default=20, help="每个词库最多显示几条")
    p_search.set_defaults(func=cmd_search)

    p_export = sub.add_parser("export", help="把某个词库导出成 txt")
    p_export.add_argument("table", help="词库名，如 cn_dicts/base、it、enword")
    p_export.add_argument("--out", default="", help="输出文件名")
    p_export.set_defaults(func=cmd_export)

    p_user = sub.add_parser("user", help="用户词库（学到的词）在哪、怎么看")
    p_user.set_defaults(func=cmd_user)

    args = parser.parse_args(argv)
    if not getattr(args, "func", None):
        parser.print_help()
        return 0
    return args.func(args) or 0


if __name__ == "__main__":
    sys.exit(main())

