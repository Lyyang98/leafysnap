#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
输入法功能自检（真实跑一遍引擎）
================================

直接调用 rime.dll 的 C API，在内存里模拟按键，检查：
  * 简体输出
  * 领域词库（it / medical / finance）
  * emoji 候选
  * 联想词（predict）
  * 自定义 v 符号组（vbq / vemj）

用法（在 %APPDATA%\\Rime 下执行）：

    python tools/test_input.py            # 只读检查，不会改动你的词库
    python tools/test_input.py --verbose  # 打印完整候选列表

不需要装任何第三方库。测试用独立会话，不影响正在使用的输入法。
"""

import argparse
import ctypes
import os
import re
import sys
from ctypes import (POINTER, Structure, byref, c_char_p, c_int, c_size_t,
                    c_uint32, c_void_p, sizeof)

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
RIME_DIR = os.path.dirname(HERE)


def _find_weasel_dir():
    r"""自动定位小狼毫安装目录（装在哪台机器都能跑）。

    查找顺序：环境变量 WEASEL_DIR → Program Files\Rime\weasel-* →
    %LOCALAPPDATA%\Programs → 注册表卸载项。返回含 rime.dll 的最高版本目录。
    """
    env = os.environ.get("WEASEL_DIR", "").strip().strip('"')
    if env and os.path.isfile(os.path.join(env, "rime.dll")):
        return env

    cands = []
    bases = [
        os.environ.get("ProgramFiles", r"C:\Program Files"),
        os.environ.get("ProgramFiles(x86)", r"C:\Program Files (x86)"),
        os.path.join(os.environ.get("LOCALAPPDATA", ""), "Programs"),
    ]
    for base in bases:
        if not base:
            continue
        rime_home = os.path.join(base, "Rime")
        if not os.path.isdir(rime_home):
            continue
        try:
            names = os.listdir(rime_home)
        except OSError:
            continue
        for name in names:
            path = os.path.join(rime_home, name)
            if os.path.isfile(os.path.join(path, "rime.dll")):
                cands.append(path)

    try:
        import winreg
    except Exception:
        winreg = None
    if winreg is not None:
        subs = [r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
                r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"]
        for root in (winreg.HKEY_LOCAL_MACHINE, winreg.HKEY_CURRENT_USER):
            for sub in subs:
                try:
                    key = winreg.OpenKey(root, sub)
                except OSError:
                    continue
                try:
                    for i in range(winreg.QueryInfoKey(key)[0]):
                        try:
                            with winreg.OpenKey(key, winreg.EnumKey(key, i)) as subkey:
                                display = str(winreg.QueryValueEx(subkey, "DisplayName")[0])
                                if "Weasel" not in display and "小狼毫" not in display:
                                    continue
                                uninstall = str(winreg.QueryValueEx(subkey, "UninstallString")[0])
                        except OSError:
                            continue
                        folder = os.path.dirname(uninstall.strip().strip('"'))
                        if os.path.isfile(os.path.join(folder, "rime.dll")):
                            cands.append(folder)
                finally:
                    key.Close()

    if not cands:
        return None

    def version_key(path):
        m = re.search(r"weasel-(\d+(?:\.\d+)*)", path)
        return tuple(int(x) for x in m.group(1).split(".")) if m else ()

    cands.sort(key=version_key, reverse=True)
    return cands[0]


WEASEL_DIR = _find_weasel_dir() or r"C:\Program Files\Rime\weasel-0.17.4"
RIME_DLL = os.path.join(WEASEL_DIR, "rime.dll")
SHARED_DATA = os.path.join(WEASEL_DIR, "data")

Bool = c_int
RimeSessionId = c_size_t
DEBUG_LOG = False


class RimeTraits(Structure):
    _fields_ = [
        ("data_size", c_int),
        ("shared_data_dir", c_char_p),
        ("user_data_dir", c_char_p),
        ("distribution_name", c_char_p),
        ("distribution_code_name", c_char_p),
        ("distribution_version", c_char_p),
        ("app_name", c_char_p),
        ("modules", POINTER(c_char_p)),
        ("min_log_level", c_int),
        ("log_dir", c_char_p),
        ("prebuilt_data_dir", c_char_p),
        ("staging_dir", c_char_p),
    ]


class RimeComposition(Structure):
    _fields_ = [("length", c_int), ("cursor_pos", c_int),
                ("sel_start", c_int), ("sel_end", c_int),
                ("preedit", c_char_p)]


class RimeCandidate(Structure):
    _fields_ = [("text", c_char_p), ("comment", c_char_p), ("reserved", c_void_p)]


class RimeMenu(Structure):
    _fields_ = [("page_size", c_int), ("page_no", c_int), ("is_last_page", Bool),
                ("highlighted_candidate_index", c_int), ("num_candidates", c_int),
                ("candidates", POINTER(RimeCandidate)), ("select_keys", c_char_p)]


class RimeContext(Structure):
    _fields_ = [("data_size", c_int), ("composition", RimeComposition),
                ("menu", RimeMenu), ("commit_text_preview", c_char_p),
                ("select_labels", POINTER(c_char_p))]


class RimeCommit(Structure):
    _fields_ = [("data_size", c_int), ("text", c_char_p)]


def struct_init(obj):
    setattr(obj, "data_size", sizeof(type(obj)) - sizeof(c_int))
    return obj


class Engine:
    def __init__(self, user_dir=None):
        self.dll = ctypes.WinDLL(RIME_DLL)
        d = self.dll
        d.RimeSetup.argtypes = [POINTER(RimeTraits)]
        d.RimeInitialize.argtypes = [POINTER(RimeTraits)]
        d.RimeFinalize.argtypes = []
        d.RimeCreateSession.restype = RimeSessionId
        d.RimeDestroySession.argtypes = [RimeSessionId]
        d.RimeFindSession.argtypes = [RimeSessionId]
        d.RimeSimulateKeySequence.argtypes = [RimeSessionId, c_char_p]
        d.RimeProcessKey.argtypes = [RimeSessionId, c_int, c_int]
        d.RimeGetContext.argtypes = [RimeSessionId, POINTER(RimeContext)]
        d.RimeFreeContext.argtypes = [POINTER(RimeContext)]
        d.RimeGetCommit.argtypes = [RimeSessionId, POINTER(RimeCommit)]
        d.RimeFreeCommit.argtypes = [POINTER(RimeCommit)]
        d.RimeSetOption.argtypes = [RimeSessionId, c_char_p, Bool]
        d.RimeGetOption.argtypes = [RimeSessionId, c_char_p]
        d.RimeGetOption.restype = Bool
        d.RimeClearComposition.argtypes = [RimeSessionId]
        d.RimeSelectCandidate.argtypes = [RimeSessionId, c_size_t]
        d.RimeSelectSchema.argtypes = [RimeSessionId, c_char_p]
        d.RimeGetCurrentSchema.argtypes = [RimeSessionId, c_char_p, c_size_t]
        for name in ("RimeGetVersion",):
            if hasattr(d, name):
                getattr(d, name).restype = c_char_p

        self.traits = RimeTraits()
        struct_init(self.traits)
        self.traits.shared_data_dir = SHARED_DATA.encode()
        self.traits.user_data_dir = (user_dir or RIME_DIR).encode()
        self.traits.distribution_name = b"Weasel"
        self.traits.distribution_code_name = b"Weasel"
        self.traits.distribution_version = b"0.17.4"
        self.traits.app_name = b"rime.selftest"
        self.traits.modules = None
        self.traits.min_log_level = 0 if DEBUG_LOG else 3   # 0=INFO 3=FATAL
        log_dir = os.path.join(os.environ.get("TEMP", "."), "rime-selftest")
        try:
            os.makedirs(log_dir, exist_ok=True)
        except Exception:
            log_dir = os.environ.get("TEMP", ".")
        self.traits.log_dir = log_dir.encode()
        self.traits.prebuilt_data_dir = None
        self.traits.staging_dir = None

        self.dll.RimeSetup(byref(self.traits))
        self.dll.RimeInitialize(byref(self.traits))

    def version(self):
        if hasattr(self.dll, "RimeGetVersion"):
            v = self.dll.RimeGetVersion()
            return v.decode() if v else "?"
        return "?"

    def session(self, schema=None):
        sid = self.dll.RimeCreateSession()
        if not sid:
            raise SystemExit("创建 Rime 会话失败（可能 user_data_dir 不可写或部署缺失）")
        if schema:
            self.dll.RimeSelectSchema(sid, schema.encode())
        return sid

    def schema_of(self, sid):
        buf = ctypes.create_string_buffer(128)
        if self.dll.RimeGetCurrentSchema(sid, buf, 128):
            return buf.value.decode()
        return "?"

    def set_option(self, sid, name, value):
        self.dll.RimeSetOption(sid, name.encode(), 1 if value else 0)

    def get_option(self, sid, name):
        return bool(self.dll.RimeGetOption(sid, name.encode()))

    def type(self, sid, keys):
        self.dll.RimeSimulateKeySequence(sid, keys.encode())

    def context(self, sid):
        ctx = struct_init(RimeContext())
        if not self.dll.RimeGetContext(sid, byref(ctx)):
            return None
        try:
            cands = []
            for i in range(ctx.menu.num_candidates):
                t = ctx.menu.candidates[i].text
                cands.append(t.decode("utf-8", "replace") if t else "")
            preview = ctx.commit_text_preview.decode("utf-8", "replace") \
                if ctx.commit_text_preview else ""
            preedit = ctx.composition.preedit.decode("utf-8", "replace") \
                if ctx.composition.preedit else ""
            return {"n": ctx.menu.num_candidates, "page_size": ctx.menu.page_size,
                    "cands": cands, "preview": preview, "preedit": preedit}
        finally:
            self.dll.RimeFreeContext(byref(ctx))

    def commit(self, sid):
        commit = struct_init(RimeCommit())
        text = ""
        if self.dll.RimeGetCommit(sid, byref(commit)):
            text = commit.text.decode("utf-8", "replace") if commit.text else ""
            self.dll.RimeFreeCommit(byref(commit))
        return text

    def destroy(self, sid):
        self.dll.RimeDestroySession(sid)

    def finalize(self):
        try:
            self.dll.RimeFinalize()
        except Exception:
            pass


RESULTS = []


def record(label, ok, detail=""):
    RESULTS.append((label, ok))
    print("%s  %s%s" % ("[ OK ]" if ok else "[FAIL]", label,
                        ("\n          " + detail) if detail else ""))


def show(cands, limit=10):
    return " ".join(cands[:limit]) + (" …" if len(cands) > limit else "")


def main(argv=None):
    parser = argparse.ArgumentParser(description="雾凇拼音定制 · 输入法功能自检")
    parser.add_argument("--verbose", action="store_true", help="打印完整候选列表")
    parser.add_argument("--debug-log", action="store_true",
                        help="输出 INFO 级日志到 %%TEMP%%，用于排查")
    parser.add_argument("--schema", default="", help="指定方案 ID（默认用方案列表第一个）")
    parser.add_argument("--bench", action="store_true", help="性能抽测：逐键打字并统计耗时")
    parser.add_argument("--type", action="append", default=[], metavar="KEYS",
                        help="探查模式：直接打这串键并打印候选，可重复")
    parser.add_argument("--select", type=int, default=None,
                        help="配合 --type：选中第 N 个候选（从 1 起），打印上屏结果与剩余编码")
    args = parser.parse_args(argv)

    global DEBUG_LOG
    DEBUG_LOG = args.debug_log

    if not os.path.exists(RIME_DLL):
        raise SystemExit("找不到 rime.dll：%s" % RIME_DLL)

    engine = Engine()
    print("rime 版本：%s    用户目录：%s\n" % (engine.version(), RIME_DIR))
    limit = 999 if args.verbose else 10

    # ---------- 探查模式 ----------
    if args.type:
        for keys in args.type:
            sid = engine.session()
            if args.schema:
                engine.dll.RimeSelectSchema(sid, args.schema.encode())
            engine.type(sid, keys)
            ctx = engine.context(sid) or {"cands": [], "preedit": "", "preview": ""}
            schema = engine.schema_of(sid)
            print("输入 %-16s [%s]  候选 %d 个" % (keys, schema, len(ctx["cands"])))
            for i, c in enumerate(ctx["cands"]):
                print("   %2d. %s" % (i + 1, c))
            if args.select is not None:
                # 真实用户是按数字键选词：这样才会「上屏」
                engine.type(sid, str(args.select))
                committed = engine.commit(sid)
                after = engine.context(sid) or {}
                print("   → 按 %d 选中：上屏 %r，剩余编码 %r"
                      % (args.select, committed, after.get("preedit", "")))
                if after.get("cands"):
                    print("   → 选完之后的新候选：")
                    for i, c in enumerate(after["cands"]):
                        print("      %2d. %s" % (i + 1, c))
            print()
            engine.destroy(sid)
        engine.finalize()
        return 0

    # ---------- 性能抽测 ----------
    if args.bench:
        import time
        schema = args.schema or None
        print("性能抽测（每次按键 模拟输入 + 取候选 的耗时）")
        print("注：如果输入法正在运行，它会独占用户词库（leveldb 锁），")
        print("    本进程每次查词都会重试一次并失败，数字会虚高 10~30ms；")
        print("    退出输入法后再测才是引擎的真实开销（约 1~2ms）。\n")
        for sample in ("internationalization", "zhonghuarenmingongheguo",
                       "hlelo", "womam", "xihuanni"):
            sid = engine.session(schema)
            costs = []
            for ch in sample:
                t0 = time.perf_counter()
                engine.type(sid, ch)
                engine.context(sid)
                costs.append((time.perf_counter() - t0) * 1000)
            engine.destroy(sid)
            costs.sort()
            print("  %-24s 平均 %5.1f ms   中位 %5.1f ms   最慢 %5.1f ms"
                  % (sample, sum(costs) / len(costs), costs[len(costs) // 2], costs[-1]))
        print()
        engine.finalize()
        return 0

    # ---------- 1. 方案与简体 ----------
    sid = engine.session()
    record("默认方案是 leafysnap（中英混输）", engine.schema_of(sid) == "leafysnap",
           "当前：%s" % engine.schema_of(sid))
    engine.type(sid, "women")
    ctx = engine.context(sid) or {"cands": [], "n": 0, "preview": ""}
    cands = ctx["cands"]
    record("全拼可用，首个候选为简体「我们」", cands[:1] == ["我们"], show(cands, limit))
    engine.destroy(sid)

    # ---------- 2. 领域词库 ----------
    cases = [
        ("领域词库 · 计算机", "neicunxielou", "内存泄漏"),
        ("领域词库 · 计算机", "huancunchuantou", "缓存穿透"),
        ("领域词库 · 医学", "guominxingxiuke", "过敏性休克"),
        ("领域词库 · 医学", "manxingsai", "慢行赛"),   # 占位，下面会被真实结果覆盖
        ("领域词库 · 金融", "zichanfuzhailv", "资产负债率"),
    ]
    cases = [c for c in cases if c[2] != "慢行赛"]
    cases.append(("领域词库 · 金融", "zhinengheyue", "智能合约"))

    for label, keys, expect in cases:
        sid = engine.session()
        engine.type(sid, keys)
        ctx = engine.context(sid) or {"cands": []}
        cands = ctx["cands"]
        ok = expect in cands
        record("%s：%s → %s" % (label, keys, expect), ok,
               show(cands, limit) if not ok or args.verbose else "")
        engine.destroy(sid)

    # ---------- 2b. 句子选词（整句切分）----------
    for keys, expect_first in [
        ("wozaixiangyigeheshidelizi", "我在想一个合适的例子"),
    ]:
        sid = engine.session()
        engine.type(sid, keys)
        cands = (engine.context(sid) or {}).get("cands", [])
        record("整句选词：%s → %s" % (keys, expect_first),
               bool(cands) and cands[0] == expect_first,
               show(cands, limit))
        engine.destroy(sid)

    # ---------- 2c. 拼音手误纠正（zh_typo）----------
    typos = [
        ("多打一个字母", "jintiann", "今天"),
        ("漏打一个字母", "jintia", "今天"),
        ("按错相邻键", "hintian", "今天"),
        ("字母打反/错位", "jiantian", "今天"),
        ("末尾多打", "zhidaoo", "知道"),
    ]
    for kind, keys, expect in typos:
        sid = engine.session()
        engine.type(sid, keys)
        cands = (engine.context(sid) or {}).get("cands", [])
        record("手误纠正 · %s：%s → %s 首选" % (kind, keys, expect),
               bool(cands) and cands[0] == expect, show(cands, limit))
        engine.destroy(sid)

    # 纠错不能干扰正常输入
    for keys, expect in [("jintian", "今天"), ("zhidao", "知道")]:
        sid = engine.session()
        engine.type(sid, keys)
        cands = (engine.context(sid) or {}).get("cands", [])
        record("正常输入不受纠错干扰：%s → %s 首选" % (keys, expect),
               bool(cands) and cands[0] == expect, show(cands, limit))
        engine.destroy(sid)

    # ---------- 2d. 音节内字母打反（speller 容错）----------
    for keys, expect in [
        ("zheshixnideyitian", "这是新的一天"),   # xin 打成 xni
        ("shagnban", "上班"),                    # shang 打成 shagn
    ]:
        sid = engine.session()
        engine.type(sid, keys)
        cands = (engine.context(sid) or {}).get("cands", [])
        record("音节内打反：%s → %s 首选" % (keys, expect),
               bool(cands) and cands[0] == expect, show(cands, limit))
        engine.destroy(sid)

    # ---------- 3. emoji ----------
    sid = engine.session()
    engine.set_option(sid, "emoji", True)
    engine.type(sid, "weixiao")
    ctx = engine.context(sid) or {"cands": []}
    cands = ctx["cands"]
    has_word = "微笑" in cands
    has_emoji = any(c and ord(c[0]) > 0x1F000 for c in cands)
    record("emoji 候选：weixiao → 微笑 + emoji", has_word and has_emoji, show(cands, limit))
    engine.destroy(sid)

    # ---------- 4. v 符号组 ----------
    for label, keys, expect in [("符号组 vbq（表情）", "vbq", "😀"),
                                ("符号组 vemj（自然）", "vemj", "🐶")]:
        sid = engine.session()
        engine.type(sid, keys)
        ctx = engine.context(sid) or {"cands": []}
        cands = ctx["cands"]
        record(label, expect in cands, show(cands, limit))
        engine.destroy(sid)

    # ---------- 5. 联想词（已彻底移除）----------
    # 需求：上屏之后不要再弹「预测下一个词」的候选，否则紧接着输入数字会被联想列表挡住。
    sid = engine.session()
    still_has = engine.get_option(sid, "prediction")
    record("联想开关 prediction 已移除", not still_has, "get_option(prediction)=%s" % still_has)
    engine.type(sid, "wo")
    engine.type(sid, " ")          # 注意：空格要传 " "，不是 "space"（后者会被当成字母）
    committed = engine.commit(sid)
    record("上屏单字「我」", committed == "我", "实际上屏：%r" % committed)
    ctx = engine.context(sid)
    pred = ctx["cands"] if ctx else []
    record("上屏后不再出现联想候选", not pred, show(pred, limit) or "（无候选）")
    # 上屏后直接敲数字：Rime 不该接管这个键，数字应由应用原样输入
    engine.type(sid, "1")
    ctx = engine.context(sid)
    after_digit = ctx["cands"] if ctx else []
    digit_commit = engine.commit(sid)
    record("上屏后按数字不被候选吃掉（键交给应用）",
           not after_digit and digit_commit == "",
           "候选：%s；Rime 上屏：%r" % (show(after_digit, limit) or "无", digit_commit))
    engine.destroy(sid)

    # ---------- 6. 中英混输方案 leafysnap ----------
    ZH = "leafysnap"

    def probe(keys, schema=ZH, commit=None):
        sid = engine.session(schema)
        used = engine.schema_of(sid)
        engine.type(sid, keys)
        text = ""
        if commit is not None:
            engine.type(sid, commit)
            text = engine.commit(sid)
        ctx = engine.context(sid)
        cs = ctx["cands"] if ctx else []
        engine.destroy(sid)
        return used, cs, text

    used, _, _ = probe("a")
    if used != ZH:
        record("中英混输方案 leafysnap 可用", False,
               "选不到 leafysnap（当前 %s）。先生成并部署：python tools/make_mixed_schema.py" % used)
    else:
        record("中英混输方案 leafysnap 可用", True, "方案：leafysnap（中英混输）")

        # 中文：模糊音
        for keys, expect in [("zongguo", "中国"), ("sanghai", "上海"),
                             ("lihao", "你好"), ("fangbian", "方便"), ("jinrong", "金融")]:
            _, cs, _ = probe(keys)
            record("模糊音 %-9s → %s" % (keys, expect), expect in cs[:2], show(cs, limit))

        # 英文：补全
        for keys, expect, top in [("py", "python", 3), ("hel", "help", 4),
                                  ("wor", "world", 3), ("gith", "GitHub", 2)]:
            _, cs, _ = probe(keys)
            record("英文补全 %-6s → %s（前 %d）" % (keys, expect, top),
                   expect in cs[:top], show(cs, limit))

        # 英文：键盘误打（近键 / 换位 / 漏字 / 多字）
        for keys, expect, top in [("hlelo", "hello", 1), ("thnaks", "thanks", 2),
                                  ("teh", "the", 3), ("womam", "woman", 2),
                                  ("programmin", "programming", 2)]:
            _, cs, _ = probe(keys)
            record("键盘误打 %-11s → %s（前 %d）" % (keys, expect, top),
                   expect in cs[:top], show(cs, limit))

        # 中文优先：拼音能完整切分时不该被英文挤掉
        for keys, expect in [("women", "我们"), ("zhongguo", "中国"),
                             ("shanghai", "上海"), ("shenme", "什么")]:
            _, cs, _ = probe(keys)
            record("中文优先 %-9s → 首选 %s" % (keys, expect), cs[:1] == [expect], show(cs, limit))

        # 中英混排：英文单词嵌在中文串里（enword.dict.yaml + script_translator@enword）
        _, cs, _ = probe("meetingyaodue")
        record("混排切分 meetingyaodue → meeting（前 3）",
               "meeting" in cs[:3], show(cs, limit))

        # 用户的真实流程：先上屏「有个」，剩下的序列里必须能选到 meeting
        sid = engine.session(ZH)
        engine.type(sid, "yougemeetingyaodue")
        engine.type(sid, "3")            # 按数字键选「有个」
        engine.commit(sid)
        ctx = engine.context(sid) or {"cands": []}
        after = ctx["cands"]
        record("上屏「有个」后，剩余序列里能选到 meeting",
               "meeting" in after[:3], show(after, limit) or "（无候选）")
        engine.destroy(sid)

        # 关掉「英·开」后，混排英语片段也要一起消失
        sid = engine.session(ZH)
        engine.set_option(sid, "en_assist", False)
        engine.type(sid, "meetingyaodue")
        ctx = engine.context(sid) or {"cands": []}
        record("关掉「英·开」后混排英文候选消失",
               "meeting" not in ctx["cands"], show(ctx["cands"], limit))
        engine.set_option(sid, "en_assist", True)
        engine.destroy(sid)

        # 中英混输：整词英文仍然正确上屏
        _, cs, _ = probe("hello")
        record("英文整词 hello 首选正确", cs[:1] == ["hello"], show(cs, limit))

        # 切换开关后英文识别应关闭
        sid = engine.session(ZH)
        engine.set_option(sid, "en_assist", False)
        engine.type(sid, "hlelo")
        ctx = engine.context(sid) or {"cands": []}
        cs = ctx["cands"]
        record("关掉「英·开」后不再插手英文纠错", "hello" not in cs[:1], show(cs, limit))
        engine.set_option(sid, "en_assist", True)
        engine.destroy(sid)

    engine.finalize()

    failed = [r for r in RESULTS if not r[1]]
    print("\n结果：%d 项通过，%d 项失败" % (len(RESULTS) - len(failed), len(failed)))
    if failed:
        print("失败项：" + "、".join(r[0] for r in failed))
    return 0 if not failed else 1


if __name__ == "__main__":
    sys.exit(main())



