#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
配置静态自检
============

检查「部署产物」里各项定制是否都正确合并进来了（只看 build/ 下的最终配置，
不启动引擎、不改任何文件）：

    python tools/selfcheck.py

想看真实打字效果请用 tools/test_input.py（那个会真的模拟按键）。
"""

import json
import os
import re
import sys

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
BUILD = os.path.join(ROOT, "build")

RESULTS = []


def read(name):
    path = os.path.join(BUILD, name)
    if not os.path.exists(path):
        return None
    with open(path, "r", encoding="utf-8") as fp:
        return fp.read()


def has(text, pattern):
    return text is not None and re.search(pattern, text, re.M) is not None


def check(label, ok, detail=""):
    RESULTS.append(bool(ok))
    print("%s  %s%s" % ("[ OK ]" if ok else "[FAIL]", label,
                        ("  " + detail) if detail else ""))
    return ok


def main():
    if not os.path.isdir(BUILD):
        raise SystemExit("还没有 build/ 目录，请先重新部署。")

    default = read("default.yaml")
    mixed = read("leafysnap.schema.yaml")
    pure = read("rime_ice.schema.yaml")
    weasel = read("weasel.yaml")

    if default is None or mixed is None:
        raise SystemExit("build/ 里缺少方案文件，请在托盘菜单点一次「重新部署」。")

    print("== 方案列表 ==")
    check("默认方案是 leafysnap（中英混输）",
          has(default, r"schema_list:\s*\n\s*-\s*schema:\s*leafysnap"))
    check("方案列表里有 leafysnap", has(default, r"schema:\s*leafysnap"))
    check("候选数 page_size = 7", has(default, r"page_size:\s*7\b"))

    print("\n== 中英混输 · 中文侧 ==")
    check("模糊音已开（平翘舌 zh/z）", has(mixed, r"derive/\^\(\[zcs\]\)h/\$1/"))
    check("模糊音已开（n/l）", has(mixed, r"derive/\^n/l/"))
    check("模糊音已开（前后鼻音 in/ing）", has(mixed, r"derive/in\$/ing/"))
    check("独立拼写索引 prism: leafysnap", has(mixed, r"^  prism:\s*leafysnap"))
    for name in ("leafysnap.prism.bin", "rime_ice.prism.bin"):
        p = os.path.join(BUILD, name)
        check("%s 存在" % name, os.path.exists(p),
              "%.0f KB" % (os.path.getsize(p) / 1024) if os.path.exists(p) else "缺失")

    print("\n== 中英混输 · 英文侧 ==")
    check("英文识别器已挂到 filters", has(mixed, r"lua_filter@\*en_assist"))
    check("en_assist 配置块存在", has(mixed, r"^en_assist:"))
    for f, desc in ((os.path.join(ROOT, "lua", "en_assist.lua"), "识别器脚本"),
                    (os.path.join(ROOT, "lua", "en_words.lua"), "英文词表数据"),
                    (os.path.join(ROOT, "lua", "pinyin_syllables.lua"), "拼音音节表")):
        check("%s %s" % (os.path.basename(f), desc), os.path.exists(f),
              "%.0f KB" % (os.path.getsize(f) / 1024) if os.path.exists(f) else "缺失")

    print("\n== 中英混排切分（enword）==")
    check("leafysnap 挂了 script_translator@enword",
          has(mixed, r"script_translator@enword"))
    check("enword 配置块指向 enword 词库",
          has(mixed, r"^enword:\s*\n(?:\s+.*\n)*?\s+dictionary:\s*enword"))
    check("enword 已声明为依赖", has(mixed, r"dependencies:(?:\s*\n\s+-\s*\S+)*\s*\n\s+-\s*enword"))
    for name, desc in (("enword.dict.yaml", "英文词库源"),
                       ("enword.schema.yaml", "英文词库 schema")):
        p = os.path.join(ROOT, name)
        check("%s %s" % (name, desc), os.path.exists(p))
    for name in ("enword.table.bin", "enword.prism.bin"):
        p = os.path.join(BUILD, name)
        check("build/%s" % name, os.path.exists(p),
              "%.0f KB" % (os.path.getsize(p) / 1024) if os.path.exists(p) else "缺失")

    print("\n== 开关与快捷键 ==")
    check("快捷键 英·开/关（Ctrl+Shift+E）", has(mixed, r"toggle:\s*en_assist"))
    check("联想快捷键已移除（Ctrl+Shift+P 不再占用）", not has(mixed, r"toggle:\s*prediction"))

    print("\n== 中文手误纠正（zh_typo）==")
    check("过滤器已挂到 filters（在 en_assist 之前）",
          has(mixed, r"lua_filter@\*zh_typo"),
          "未挂载" if not has(mixed, r"lua_filter@\*zh_typo") else "")
    script = os.path.join(ROOT, "lua", "zh_typo.lua")
    index = os.path.join(ROOT, "lua", "zh_typo_index.lua")
    check("lua/zh_typo.lua 存在", os.path.exists(script),
          "%.0f KB" % (os.path.getsize(script) / 1024) if os.path.exists(script) else "缺失")
    check("lua/zh_typo_index.lua 存在", os.path.exists(index),
          "%.0f KB" % (os.path.getsize(index) / 1024) if os.path.exists(index) else "缺失")
    check("开关 zh_typo/enabled 已写入方案",
          has(mixed, r"^zh_typo:") and has(mixed, r"enabled:"))

    print("\n== 语法模型（octagram）==")
    check("方案里配了 grammar/language", has(mixed, r"language:\s*\"?wanxiang-lts"),
          "" if has(mixed, r"language:\s*\"?wanxiang-lts") else "未配置语法模型")
    check("grammar 搭配长度参数已写入",
          has(mixed, r"collocation_max_length:") and has(mixed, r"collocation_min_length:"))
    gram = os.path.join(ROOT, "wanxiang-lts-zh-hans.gram")
    if os.path.exists(gram):
        size = os.path.getsize(gram) / 1024 / 1024
        check("模型文件 wanxiang-lts-zh-hans.gram", size > 300,
              "%.1f MB" % size)
    else:
        check("模型文件 wanxiang-lts-zh-hans.gram", False, "缺失（不影响可用，只是少了整句排序）")

    print("\n== 句子选词（priority 置顶词，已退休）==")
    dict_yaml = None
    for cand in ("rime_ice.dict.yaml", "leafysnap.dict.yaml"):
        p = os.path.join(ROOT, cand)
        if os.path.exists(p):
            with open(p, "r", encoding="utf-8", errors="replace") as fp:
                dict_yaml = fp.read()
            break
    m = re.search(r"^import_tables:\n((?:  .*\n)+)", dict_yaml or "", re.M)
    tables = [l.strip() for l in (m.group(1).splitlines() if m else [])]
    mounted = any(l.startswith("- domain_dicts/priority") for l in tables)
    check("priority 词库未挂载（由语法模型接手）", not mounted,
          "仍挂载着；语法模型已能处理，可注释掉" if mounted else "")

    print("\n== 联想（已彻底移除）/ Emoji ==")
    for label, text in (("leafysnap", mixed), ("rime_ice", pure)):
        check("%s 没有挂 predictor" % label,
              not has(text, r"^\s*-\s*\"?predictor\"?$"),
              "仍有 predictor 挂载" if has(text, r"^\s*-\s*\"?predictor\"?$") else "")
        check("%s 没有挂 predict_translator" % label,
              not has(text, r"^\s*-\s*\"?predict_translator\"?$"))
    check("prediction 开关已注销", not has(mixed, r"name:\s*prediction"))
    check("没有 predictor 配置块", not has(mixed, r"^predictor:", ))
    check("emoji 转换配置 emoji.json", has(mixed, r'opencc_config:\s*"?emoji\.json"?'))
    missing = [k for k in ("vbq", "vsh", "vemj", "vsp", "vcl", "vwp", "vfu")
               if not has(mixed, r"^\s{4}%s:\s*\[" % k)]
    check("7 个 emoji 符号组都已合并", not missing,
          "缺：" + "、".join(missing) if missing else "")

    print("\n== 外观 / 词库 ==")
    check("配色 lost_temple", "color_scheme: lost_temple" in (weasel or ""))
    check("候选竖排", "horizontal: false" in (weasel or ""))
    table = os.path.join(BUILD, "rime_ice.table.bin")
    check("主词库已编译", os.path.exists(table),
          "%.1f MB" % (os.path.getsize(table) / 1024 / 1024) if os.path.exists(table) else "缺失")

    reg_path = os.path.join(ROOT, "domain_dicts", "registry.json")
    if os.path.exists(reg_path):
        with open(reg_path, "r", encoding="utf-8") as fp:
            reg = json.load(fp)
        domains = reg.get("domains", [])
        check("领域词库已登记", bool(domains),
              "、".join("%s(%s词)" % (d["name"], d.get("entries", "?")) for d in domains))
    else:
        check("领域词库已登记", False, "domain_dicts/registry.json 不存在")

    failed = RESULTS.count(False)
    print("\n结果：%d 项通过，%d 项失败" % (len(RESULTS) - failed, failed))
    if failed == 0:
        print("下一步可以直接跑：python tools/test_input.py（真实模拟打字）")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
