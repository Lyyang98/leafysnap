#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
领域词库导入工具（Rime / 小狼毫 · 雾凇拼音框架）
=================================================

把任意纯文本词表转成 Rime 词库（domain_dicts/<name>.dict.yaml），
并自动挂载到 rime_ice.dict.yaml 的 import_tables 里。

只用 Python 标准库，无需 pip install。
在 Rime 用户目录（%APPDATA%\\Rime）下执行：

  # 1) 看看当前有哪些领域词库
  python tools/import_dict.py list

  # 2) 导入一个词表
  python tools/import_dict.py import 我的词表.txt --name cet6 --title "大学英语六级"

  # 3) 临时关掉 / 打开某个领域词库（改完仍需重新部署）
  python tools/import_dict.py disable medical
  python tools/import_dict.py enable  medical

  # 4) rime_ice.dict.yaml 被升级覆盖后，一键把挂载区块写回去
  python tools/import_dict.py apply

  # 5) 体检：检查挂载项与文件是否一致
  python tools/import_dict.py check

源文件格式（UTF-8 纯文本，三种写法都支持，可混用）：
  内存泄漏                  # 只有词 → 权重用默认值，拼音由 Rime 依字表自动注音
  内存泄漏|nei cun xie lou   # 词|拼音（可选）
  内存泄漏|nei cun xie lou|800   # 词|拼音|权重
  内存泄漏|800              # 词|权重（当第二列是纯数字时按权重处理）
  也支持用 <TAB> 分隔同样的列。
  「#」开头的行是注释，空行忽略。

注：写拼音是可选的。不写拼音时 Rime 会按方案字表自动注音，
    多音字偶尔会注错，这种词自己补一下拼音即可。
"""

import argparse
import datetime
import json
import os
import re
import sys


def _setup_stdout():
    for stream in (sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass


_setup_stdout()

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
RIME_DIR = os.path.dirname(TOOLS_DIR)
DOMAIN_DIR = os.path.join(RIME_DIR, "domain_dicts")
REGISTRY_PATH = os.path.join(DOMAIN_DIR, "registry.json")
MAIN_DICT = os.path.join(RIME_DIR, "rime_ice.dict.yaml")
MAIN_DICT_BAK = os.path.join(DOMAIN_DIR, ".rime_ice.dict.yaml.bak")


def rel_source(path):
    """把源词表路径记成相对用户目录的形式。

    这样 registry.json 不会写死 C:\\Users\\某人\\...，换机器、换仓库位置都还能对上；
    落在用户目录外面的路径才保留绝对路径。
    """
    try:
        rel = os.path.relpath(os.path.abspath(path), RIME_DIR).replace("\\", "/")
        if not rel.startswith(".."):
            return rel
    except ValueError:
        pass
    return os.path.abspath(path)

BEGIN_MARK = "# ==== DOMAIN DICTS BEGIN"
END_MARK = "# ==== DOMAIN DICTS END ===="

NAME_RE = re.compile(r"^[a-z0-9_]+$")
WEIGHT_RE = re.compile(r"^\d+(\.\d+)?$")
PINYIN_RE = re.compile(r"^[a-zü]+(?:'?[a-zü]+)*(?: [a-zü]+(?:'?[a-zü]+)*)*$")
DEFAULT_WEIGHT = 600


# --------------------------------------------------------------------------
# 注册表
# --------------------------------------------------------------------------
def load_registry():
    if os.path.exists(REGISTRY_PATH):
        with open(REGISTRY_PATH, "r", encoding="utf-8") as fp:
            data = json.load(fp)
        data.setdefault("domains", [])
        return data
    return {"domains": []}


def save_registry(reg):
    os.makedirs(DOMAIN_DIR, exist_ok=True)
    reg["domains"].sort(key=lambda d: d["name"])
    with open(REGISTRY_PATH, "w", encoding="utf-8", newline="\n") as fp:
        json.dump(reg, fp, ensure_ascii=False, indent=2)
        fp.write("\n")


def find_domain(reg, name):
    for d in reg["domains"]:
        if d["name"] == name:
            return d
    return None


# --------------------------------------------------------------------------
# 解析源词表
# --------------------------------------------------------------------------
def split_fields(line):
    if "\t" in line:
        return [f.strip() for f in line.split("\t")]
    if "|" in line:
        return [f.strip() for f in line.split("|")]
    if line.count(",") >= 1 and not re.search(r"[，、；]", line):
        parts = [f.strip() for f in line.split(",")]
        if len(parts) >= 2:
            return parts
    return [line.strip()]


def parse_source(path, default_weight):
    entries = {}
    skipped = []
    with open(path, "r", encoding="utf-8-sig", errors="replace") as fp:
        for lineno, raw in enumerate(fp, 1):
            line = raw.rstrip("\r\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            fields = split_fields(line)
            text = fields[0]
            if not text:
                continue
            code = None
            weight = default_weight
            rest = [f for f in fields[1:] if f != ""]
            if len(rest) == 1:
                if WEIGHT_RE.match(rest[0]):
                    weight = float(rest[0]) if "." in rest[0] else int(rest[0])
                elif PINYIN_RE.match(rest[0]):
                    code = " ".join(rest[0].split())
                else:
                    skipped.append((lineno, line, "第二列既不是权重也不是拼音"))
                    continue
            elif len(rest) >= 2:
                if PINYIN_RE.match(rest[0]):
                    code = " ".join(rest[0].split())
                    value = rest[1]
                    if WEIGHT_RE.match(value):
                        weight = float(value) if "." in value else int(value)
                    else:
                        skipped.append((lineno, line, "第三列不是权重"))
                        continue
                elif WEIGHT_RE.match(rest[0]):
                    weight = float(rest[0]) if "." in rest[0] else int(rest[0])
                else:
                    skipped.append((lineno, line, "无法识别的列"))
                    continue
            if text in entries:
                if weight > entries[text][1]:
                    entries[text] = (code, weight)
            else:
                entries[text] = (code, weight)
    return entries, skipped


def fmt_weight(w):
    if isinstance(w, float) and w.is_integer():
        w = int(w)
    return str(w)


def mixed_code_warning(entries):
    """有的词给了拼音、有的没给：整列必须一致，否则给的拼音会被丢掉"""
    with_code = sum(1 for code, _ in entries.values() if code)
    if with_code == 0 or with_code == len(entries):
        return ""
    return ("！注意：%d 条里有 %d 条提供了拼音、%d 条没有。\n"
            "  Rime 词库要求「编码」整列一致，所以这次按「全部自动注音」生成，\n"
            "  那 %d 条的拼音没有被使用。要保留精确读音，请给所有词条都补上拼音。"
            % (len(entries), with_code, len(entries) - with_code, with_code))


# --------------------------------------------------------------------------
# 写词库
# --------------------------------------------------------------------------
def render_dict_yaml(name, title, entries, weight_default):
    """生成 .dict.yaml 的完整文本；entries: dict[text] = (code|None, weight)"""
    all_have_code = all(code for code, _ in entries.values())
    today = datetime.date.today().isoformat()

    rows = []
    for text, (code, weight) in entries.items():
        if all_have_code:
            rows.append("\t".join([text, code, fmt_weight(weight)]))
        else:
            rows.append("\t".join([text, fmt_weight(weight)]))

    header = [
        "# Rime dictionary",
        "# encoding: utf-8",
        "#",
        "# 领域词库：%s" % (title or name),
        "# 由 tools/import_dict.py 生成，请勿直接手改；改完源词表后重新导入。",
        "# 源文件与导入参数记录在 domain_dicts/registry.json。",
        "---",
        "name: %s" % name,
        'version: "%s"' % today,
        "sort: by_weight",
        "columns:",
        "  - text",
    ]
    if all_have_code:
        header += ["  - code", "  - weight"]
    else:
        header += ["  - weight"]
    header += ["...", ""]
    return "\n".join(header) + "\n".join(rows) + "\n"


def write_dict_yaml(name, title, entries, weight_default):
    """写文件版：返回 (路径, 条数, 是否全部带拼音)"""
    os.makedirs(DOMAIN_DIR, exist_ok=True)
    path = os.path.join(DOMAIN_DIR, name + ".dict.yaml")
    content = render_dict_yaml(name, title, entries, weight_default)
    with open(path, "w", encoding="utf-8", newline="\n") as fp:
        fp.write(content)
    all_have_code = all(code for code, _ in entries.values())
    return path, len(entries), all_have_code


# --------------------------------------------------------------------------
# 写 rime_ice.dict.yaml 的挂载区块
# --------------------------------------------------------------------------
def mount_of(d):
    """挂载名：domain_dicts/xxx 或（放在根目录的）xxx"""
    return d.get("mount") or ("domain_dicts/" + d["name"])


def build_block(reg):
    lines = ["  " + BEGIN_MARK + " (由 tools/import_dict.py 维护，可手工注释某行来禁用)"]
    width = max([len(mount_of(d)) for d in reg["domains"]] + [24]) + 8
    for d in reg["domains"]:
        prefix = "  - " if d.get("enabled", True) else "  #- "
        title = d.get("title") or d["name"]
        lines.append("%s%-*s# %s · %s 词" % (
            prefix, width, mount_of(d), title, d.get("entries", "?")))
    lines.append("  " + END_MARK)
    return "\n".join(lines) + "\n"


def sync_main_dict(reg, quiet=False):
    if not os.path.exists(MAIN_DICT):
        raise SystemExit("找不到 %s，请确认当前目录是 Rime 用户目录。" % MAIN_DICT)

    with open(MAIN_DICT, "r", encoding="utf-8") as fp:
        text = fp.read()

    if not os.path.exists(MAIN_DICT_BAK):
        with open(MAIN_DICT_BAK, "w", encoding="utf-8", newline="\n") as fp:
            fp.write(text)

    block = build_block(reg)
    lines = text.splitlines(keepends=True)

    try:
        start = next(i for i, l in enumerate(lines) if BEGIN_MARK in l)
        end = next(i for i, l in enumerate(lines) if END_MARK in l)
        new_lines = lines[:start] + [block] + lines[end + 1:]
    except StopIteration:
        # 第一次运行：插到 import_tables 里最后一个 cn_dicts 条目之后
        anchor = None
        in_imports = False
        for i, l in enumerate(lines):
            if l.strip().startswith("import_tables:"):
                in_imports = True
                anchor = i
                continue
            if in_imports:
                if l.strip().startswith("-") :
                    anchor = i
                elif l.strip() and not l.lstrip().startswith("#"):
                    break
        if anchor is None:
            raise SystemExit("rime_ice.dict.yaml 里没找到 import_tables，请手工添加挂载项。")
        if not lines[anchor].endswith("\n"):
            lines[anchor] += "\n"
        new_lines = lines[:anchor + 1] + [block] + lines[anchor + 1:]

    with open(MAIN_DICT, "w", encoding="utf-8", newline="\n") as fp:
        fp.write("".join(new_lines))

    if not quiet:
        print("已更新 %s" % MAIN_DICT)


# --------------------------------------------------------------------------
# 子命令
# --------------------------------------------------------------------------
def cmd_list(args):
    reg = load_registry()
    if not reg["domains"]:
        print("还没有导入任何领域词库。用 import 子命令导入第一个吧：")
        print("  python tools/import_dict.py import 词表.txt --name mydomain")
        return 0
    print("%-12s %-6s %-6s %-8s %s" % ("名称", "状态", "条目", "权重", "说明"))
    print("-" * 72)
    for d in reg["domains"]:
        state = "启用" if d.get("enabled", True) else "禁用"
        print("%-12s %-6s %-6s %-8s %s" % (
            d["name"], state, d.get("entries", "?"),
            d.get("weight", DEFAULT_WEIGHT), d.get("title", "")))
    print("\n禁用/启用：python tools/import_dict.py disable <名称> / enable <名称>")
    print("改完记得重新部署（托盘菜单 →【重新部署】）。")
    return 0


def cmd_import(args):
    if not NAME_RE.match(args.name):
        raise SystemExit("--name 只能用小写字母、数字、下划线，例如 cet6 / my_domain")
    reg = load_registry()

    all_entries = {}
    total_skipped = []
    for src in args.sources:
        if not os.path.exists(src):
            raise SystemExit("找不到源文件：%s" % src)
        entries, skipped = parse_source(src, args.weight)
        total_skipped += [(src,) + s for s in skipped]
        for text, (code, weight) in entries.items():
            if text not in all_entries or weight > all_entries[text][1]:
                all_entries[text] = (code, weight)

    if not all_entries:
        raise SystemExit("源文件里没有解析出任何词条。")

    # ---- 试运行：只生成内容给你看，不改任何配置 ----
    if args.dry_run:
        preview = render_dict_yaml(args.name, args.title, all_entries, args.weight)
        warns = mixed_code_warning(all_entries)
        lines = preview.split("\n")
        marker = next((i for i, l in enumerate(lines) if l.strip() == "..."), 11)
        print("=== 试运行：将生成 domain_dicts/%s.dict.yaml ===" % args.name)
        print("\n".join(lines[: marker + 1]))
        body = [l for l in lines[marker + 1:] if l.strip()]
        print("\n".join(body[:8]))
        if len(body) > 8:
            print("…… 共 %d 条词条" % len(body))
        if warns:
            print("\n" + warns)
        if args.out:
            with open(args.out, "w", encoding="utf-8", newline="\n") as fp:
                fp.write(preview)
            print("\n完整内容已写到 %s" % os.path.abspath(args.out))
        print("\n=== 将挂到 rime_ice.dict.yaml 的这一行 ===")
        print("  - domain_dicts/%s          # %s · %d 词" % (
            args.name, args.title or args.name, len(all_entries)))
        print("\n（试运行没有改动任何文件；去掉 --dry-run 才会真正写入）")
        return 0

    path, count, all_have_code = write_dict_yaml(
        args.name, args.title, all_entries, args.weight)

    print("已写入 %s（%d 条%s）" % (
        path, count,
        "，含拼音" if all_have_code else "，拼音由 Rime 自动注音"))
    warns = mixed_code_warning(all_entries)
    if warns:
        print(warns)

    if total_skipped:
        print("跳过 %d 行无法解析的内容（前 5 条）：" % len(total_skipped))
        for src, lineno, line, why in total_skipped[:5]:
            print("  %s:%s  %s  ← %s" % (os.path.basename(src), lineno, line, why))

    domain = find_domain(reg, args.name)
    payload = {
        "name": args.name,
        "title": args.title or args.name,
        "enabled": not args.disable,
        "weight": args.weight,
        "entries": count,
        "file": "domain_dicts/%s.dict.yaml" % args.name,
        "mount": "domain_dicts/%s" % args.name,
        "sources": [rel_source(s) for s in args.sources],
        "imported_at": datetime.datetime.now().isoformat(timespec="seconds"),
    }
    if domain:
        domain.update(payload)
    else:
        reg["domains"].append(payload)
    save_registry(reg)
    sync_main_dict(reg)
    print("已挂载到 rime_ice.dict.yaml。请重新部署（托盘菜单 →【重新部署】）后生效。")
    return 0


def cmd_register(args):
    """把一个现成的 .dict.yaml 挂上去（不转换内容）"""
    target = args.file.replace("\\", "/")
    path = target
    if not os.path.exists(path):
        path = os.path.join(RIME_DIR, target)
    if not os.path.exists(path):
        raise SystemExit("找不到词库文件：%s" % args.file)

    with open(path, "r", encoding="utf-8", errors="replace") as fp:
        head = fp.read(4000)
    m = re.search(r"^name:\s*\"?([\w-]+)\"?", head, re.M)
    if not m:
        raise SystemExit("这个文件没有 name: 字段，不像是 Rime 词库。\n"
                         "如果是纯文本词表，请用 import 子命令。")
    name = m.group(1)
    if not NAME_RE.match(name):
        raise SystemExit("词库 name（%s）只能用小写字母数字下划线，建议改一下。" % name)

    body = 0
    started = False
    with open(path, "r", encoding="utf-8", errors="replace") as fp:
        for line in fp:
            if not started:
                if line.strip() == "...":
                    started = True
                continue
            if line.strip() and not line.lstrip().startswith("#"):
                body += 1

    relpath = os.path.relpath(path, RIME_DIR).replace("\\", "/")
    mount = relpath[: -len(".dict.yaml")]

    reg = load_registry()
    domain = find_domain(reg, name)
    payload = {
        "name": name,
        "title": args.title or name,
        "enabled": not args.disable,
        "weight": 0,
        "entries": body,
        "file": relpath,
        "mount": mount,
        "sources": [rel_source(path)],
        "imported_at": datetime.datetime.now().isoformat(timespec="seconds"),
    }
    if domain:
        domain.update(payload)
    else:
        reg["domains"].append(payload)
    save_registry(reg)
    sync_main_dict(reg)
    print("已把现成词库 %s（name: %s，%d 条）挂到 rime_ice.dict.yaml。" % (relpath, name, body))
    print("重新部署后生效。")
    return 0


def set_enabled(name, enabled):
    reg = load_registry()
    d = find_domain(reg, name)
    if not d:
        raise SystemExit("没有名为 %s 的领域词库。先执行 list 看看。" % name)
    d["enabled"] = enabled
    save_registry(reg)
    sync_main_dict(reg)
    print("已将 %s 设为「%s」。" % (name, "启用" if enabled else "禁用"))
    print("重新部署后生效。")


def cmd_enable(args):
    set_enabled(args.name, True)
    return 0


def cmd_disable(args):
    set_enabled(args.name, False)
    return 0


def cmd_apply(args):
    reg = load_registry()
    sync_main_dict(reg)
    print("已按 registry.json 重写挂载区块。重新部署后生效。")
    return 0


def cmd_check(args):
    reg = load_registry()
    problems = 0
    for d in reg["domains"]:
        path = os.path.join(RIME_DIR, d["file"].replace("/", os.sep))
        if not os.path.exists(path):
            print("[缺失] %-12s 词库文件不存在：%s" % (d["name"], d["file"]))
            problems += 1
            continue
        n = 0
        body = False
        with open(path, "r", encoding="utf-8") as fp:
            for line in fp:
                stripped = line.strip()
                if not body:
                    if stripped == "...":
                        body = True
                    continue
                if stripped and not stripped.startswith("#"):
                    n += 1
        state = "启用" if d.get("enabled", True) else "禁用"
        print("[正常] %-12s %-4s %d 行  %s" % (d["name"], state, n, d["file"]))

    with open(MAIN_DICT, "r", encoding="utf-8") as fp:
        main = fp.read()
    for d in reg["domains"]:
        expected = "domain_dicts/%s" % d["name"]
        if expected not in main:
            print("[未挂载] %s 没有出现在 rime_ice.dict.yaml 里，执行 apply 修复。" % d["name"])
            problems += 1
    print("\n检查完成，问题 %d 个。" % problems)
    return 0 if problems == 0 else 1


def main(argv=None):
    parser = argparse.ArgumentParser(
        prog="import_dict.py",
        description="Rime / 雾凇拼音 · 领域词库导入工具",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=__doc__,
    )
    sub = parser.add_subparsers(dest="cmd")

    p_import = sub.add_parser("import", help="导入词表")
    p_import.add_argument("sources", nargs="+", help="源词表文件（UTF-8 文本）")
    p_import.add_argument("--name", required=True, help="词库英文标识，如 cet6、medical2")
    p_import.add_argument("--title", default="", help="中文说明，如「大学英语六级」")
    p_import.add_argument("--weight", type=int, default=DEFAULT_WEIGHT, help="默认权重")
    p_import.add_argument("--disable", action="store_true", help="导入但不启用")
    p_import.add_argument("--dry-run", action="store_true",
                          help="只预览生成结果，不改任何配置文件")
    p_import.add_argument("--out", default="", help="配合 --dry-run：把预览内容写到这个文件")
    p_import.set_defaults(func=cmd_import)

    p_reg = sub.add_parser("register", help="把现成的 .dict.yaml 挂上去（不转换）")
    p_reg.add_argument("file", help="词库文件路径，如 domain_dicts/law.dict.yaml")
    p_reg.add_argument("--title", default="", help="中文说明")
    p_reg.add_argument("--disable", action="store_true", help="挂上但不启用")
    p_reg.set_defaults(func=cmd_register)

    p_list = sub.add_parser("list", help="列出已导入的领域词库")
    p_list.set_defaults(func=cmd_list)

    p_enable = sub.add_parser("enable", help="启用某个领域词库")
    p_enable.add_argument("name")
    p_enable.set_defaults(func=cmd_enable)

    p_disable = sub.add_parser("disable", help="禁用某个领域词库")
    p_disable.add_argument("name")
    p_disable.set_defaults(func=cmd_disable)

    p_apply = sub.add_parser("apply", help="按 registry.json 重写挂载区块")
    p_apply.set_defaults(func=cmd_apply)

    p_check = sub.add_parser("check", help="检查挂载状态")
    p_check.set_defaults(func=cmd_check)

    args = parser.parse_args(argv)
    if not getattr(args, "func", None):
        parser.print_help()
        return 0
    return args.func(args) or 0


if __name__ == "__main__":
    sys.exit(main())

