#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Emoji 符号组注入工具
====================

雾凇拼音自带的「表情」符号组只收录了 ☻ ☺ ☹ 三个字符，
本脚本把 symbols_v.yaml 里的表情组替换成完整的 emoji 分类：
  vbq   表情（笑脸 / 情绪 / 动物脸）
  vsh   手势与人物
  vemj  常用 emoji 合集（自然、食物、交通、物品、符号）

用法（在 %APPDATA%\\Rime 下执行，改完记得重新部署）：
  python tools/apply_emoji.py           # 注入 / 更新
  python tools/apply_emoji.py --revert  # 恢复成原版三字符表情组

脚本可重复运行（幂等）：它维护 symbols_v.yaml 里
「EMOJI GROUPS BEGIN / END」之间的区块。
升级 rime-ice 覆盖了 symbols_v.yaml 之后，重新跑一次即可恢复。
"""

import argparse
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
SYMBOLS = os.path.join(RIME_DIR, "symbols_v.yaml")

BEGIN = "  # ==== EMOJI GROUPS BEGIN (由 tools/apply_emoji.py 维护) ===="
END = "  # ==== EMOJI GROUPS END ===="

FACES = """
😀😃😄😁😆😅🤣😂🙂🙃😉😊😇🥰😍🤩😘😗😚😙🥲😋😛😜🤪😝🤑🤗🤭🫢🫣🤫🤔🫡🤐🤨😐😑😶🫥😏😒🙄😬🤥😌😔😪🤤😴😷🤒🤕🤢🤮🤧🥵🥶🥴😵🤯🤠🥳🥸😎🤓🧐😕🫤😟🙁☹😮😯😲😳🥺😦😧😨😰😥😢😭😱😖😣😞😓😩😫🥱😤😡😠🤬😈👿💀☠💩🤡👹👺👻👽👾🤖😺😸😹😻😼😽🙀😿😾🙈🙉🙊
"""

HANDS = """
👋🤚🖐✋🖖🫱🫲🫳🫴👌🤌🤏✌🤞🫰🤟🤘🤙👈👉👆🖕👇☝🫵👍👎✊👊🤛🤜👏🙌🫶👐🤲🤝🙏💅🤳💪🦾🦿🦵🦶👂🦻👃🧠🫀🫁🦷🦴👀👁👅👄🫦👶🧒👦👧🧑👱👨🧔👩🧓👴👵🙍🙎🙅🙆💁🙋🧏🙇🤦🤷👮🕵💂🥷👷🤴👸👳👲🧕🤵👰🤰🤱👼🎅🤶🦸🦹🧙🧚🧛🧜🧝🧞🧟💆💇🚶🧍🧎🏃💃🕺🕴👯🧖🧗🤺🏇⛷🏂🏌🏄🚣🏊⛹🏋🚴🚵🤸🤼🤽🤾🤹🧘🛀🛌👭👫👬💏💑👪
"""

COMMON = """
🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐽🐸🐵🐒🐔🐧🐦🐤🐣🐥🦆🦅🦉🦇🐺🐗🐴🦄🐝🐛🦋🐌🐞🐜🪰🦟🦗🕷🕸🦂🐢🐍🦎🦖🦕🐙🦑🦐🦞🦀🐡🐠🐟🐬🐳🐋🦈🦭🐊🐅🐆🦓🦍🦧🦣🐘🦛🦏🐪🐫🦒🦘🦬🐃🐂🐄🐎🐖🐏🐑🦙🐐🦌🐕🐩🦮🐈🐓🦃🦤🦚🦜🦢🦩🕊🐇🦝🦨🦡🦫🦦🦥🐁🐀🐿🦔🐾🐉🐲🌵🎄🌲🌳🌴🪵🌱🌿☘🍀🎍🎋🍃🍂🍁🍄🐚🪸🌾💐🌷🌹🥀🌺🌸🌼🌻🌞🌝🌚🌛🌜🌙🌎🌍🌏🪐💫⭐🌟✨⚡☄💥🔥🌪🌈☀🌤⛅🌥☁🌦🌧⛈🌩🌨❄☃⛄🌬💨💧💦🫧☔☂🌊🌫
🍇🍈🍉🍊🍋🍌🍍🥭🍎🍏🍐🍑🍒🍓🫐🥝🍅🫒🥥🥑🍆🥔🥕🌽🌶🫑🥒🥬🥦🧄🧅🥜🫘🌰🍞🥐🥖🫓🥨🥯🥞🧇🧀🍖🍗🥩🥓🍔🍟🍕🌭🥪🌮🌯🫔🥙🧆🥚🍳🥘🍲🫕🥣🥗🍿🧈🧂🥫🍱🍘🍙🍚🍛🍜🍝🍠🍢🍣🍤🍥🥮🍡🥟🥠🥡🦀🦞🦐🦑🦪🍦🍧🍨🍩🍪🎂🍰🧁🥧🍫🍬🍭🍮🍯🍼🥛☕🫖🍵🍶🍾🍷🍸🍹🍺🍻🥂🥃🥤🧋🧃🧉🧊🥄🍴🍽🥢🥡
🚗🚕🚙🚌🚎🏎🚓🚑🚒🚐🛻🚚🚛🚜🛴🚲🛵🏍🛺🚨🚔🚍🚘🚖🚡🚠🚟🚃🚋🚞🚝🚄🚅🚈🚂🚆🚇🚊🚉✈🛫🛬🛩💺🛰🚀🛸🚁🛶⛵🚤🛥🛳⛴🚢⚓🪝⛽🚧🚦🚥🚏🗺🗿🗽🗼🏰🏯🏟🎡🎢🎠⛲⛱🏖🏝🏜🌋⛰🏔🗻🏕⛺🛖🏠🏡🏘🏚🏗🏭🏢🏬🏣🏤🏥🏦🏨🏩🏪🏫🏛⛪🕌🛕🕍⛩🕋
⌚📱📲💻⌨🖥🖨🖱🖲🕹🗜💽💾💿📀📼📷📸📹🎥📽🎞📞☎📟📠📺📻🎙🎚🎛🧭⏱⏲⏰🕰⌛⏳📡🔋🪫🔌💡🔦🕯🪔🧯🛢💸💵💴💶💷🪙💰💳🧾💎⚖🪜🧰🪛🔧🔨⚒🛠⛏🪚🔩⚙🪤🧱⛓🧲🔫💣🧨🪓🔪🗡⚔🛡🚬⚰🪦⚱🏺🔮📿🧿🪬💈⚗🔭🔬🕳🩹🩺💊💉🩸🧬🦠🧫🧪🌡🧹🪠🧺🧻🚽🚰🚿🛁🛀🧼🪥🪒🧽🪣🔑🗝🚪🪑🛋🛏🛌🧸🪆🖼🪞🪟🛍🛒🎁🎈🎏🎀🪄📦📫📪📬📭📮📯📜📃📄📑📊📈📉🗒🗓📆📅🗑📇🗃🗳🗄📋📁📂🗂🗞📰📓📔📒📕📗📘📙📚📖🔖🧷🔗📎🖇📐📏🧮📌📍✂🖊🖋✒🖌🖍📝✏🔍🔎🔏🔐🔒🔓
❤🧡💛💚💙💜🖤🤍🤎💔❣💕💞💓💗💖💘💝💟☮✝☪🕉☸✡🔯🕎☯☦🛐⛎♈♉♊♋♌♍♎♏♐♑♒♓⚛☢☣📴📳🈶🈚🈸🈺🈷✴🆚💮🉐㊙㊗🈴🈵🈹🈲🅰🅱🆎🆑🅾🆘❌⭕🛑⛔📛🚫💯💢♨🚷🚯🚳🚱🔞📵🚭❗❕❓❔‼⁉🔅🔆〽⚠🚸🔱⚜🔰♻✅🈯💹❇✳❎🌐💠Ⓜ🌀💤🏧🚾♿🅿🛗🈳🈂🛂🛃🛄🛅🚹🚺🚼⚧🚻🚮🎦📶🈁🔣ℹ🔤🔡🔠🆖🆗🆙🆒🆕🆓🔢⏏🎵🎶➕➖➗✖♾💲💱™©®〰➰➿🔚🔙🔛🔝🔜✔☑🔘🔴🟠🟡🟢🔵🟣⚫⚪🟤🔺🔻🔸🔹🔶🔷🔳🔲▪▫◾◽◼◻🟥🟧🟨🟩🟦🟪⬛⬜🟫🔈🔇🔉🔊🔔🔕📣📢💬💭🗯♠♣♥♦🃏🎴🀄🕐🕑🕒🕓🕔🕕🕖🕗🕘🕙🕚🕛
"""

INDEX_ADD = '"vemj(动物/自然)","vsp(食物/饮品)","vcl(交通/场所)","vwp(物品/数码)","vfu(符号/标记)","vsh(手势/人物)"'


# COMMON 里每一行是一个分类，顺序与下面的命名一一对应
COMMON_NAMES = [
    ("vemj", "动物 / 自然 / 天气"),
    ("vsp", "食物 / 饮品"),
    ("vcl", "交通 / 场所"),
    ("vwp", "物品 / 数码"),
    ("vfu", "符号 / 标记"),
]


SKIP_CODEPOINTS = {0xFE0E, 0xFE0F, 0x200D, 0x20E3}


def yaml_list(s):
    """把一串 emoji 变成 YAML 流式列表（去掉变体选择符 / 连字符 / 肤色修饰符）"""
    chars, seen = [], set()
    for c in s:
        code = ord(c)
        if c.isspace():
            continue
        if code in SKIP_CODEPOINTS:
            continue
        if 0x1F3FB <= code <= 0x1F3FF:      # 肤色修饰符
            continue
        if c in seen:
            continue
        seen.add(c)
        chars.append(c)
    return "[" + ", ".join(chars) + "]"


def build_region():
    blocks = [b for b in COMMON.strip().splitlines() if b.strip()]
    if len(blocks) != len(COMMON_NAMES):
        raise SystemExit("COMMON 的分类行数与 COMMON_NAMES 不匹配（%d vs %d）"
                         % (len(blocks), len(COMMON_NAMES)))
    lines = [BEGIN,
             "  'vbq': " + yaml_list(FACES) + "   # 表情",
             "  'vsh': " + yaml_list(HANDS) + "   # 手势与人物"]
    for (name, comment), block in zip(COMMON_NAMES, blocks):
        lines.append("  '%s': %s   # %s" % (name, yaml_list(block), comment))
    lines.append(END)
    return "\n".join(lines) + "\n"


def inject(text):
    region = build_region()
    lines = text.splitlines(keepends=True)

    begin_idx = next((i for i, l in enumerate(lines) if BEGIN.strip() in l), None)
    end_idx = next((i for i, l in enumerate(lines) if END.strip() in l), None)
    if begin_idx is not None and end_idx is not None and end_idx > begin_idx:
        lines = lines[:begin_idx] + [region] + lines[end_idx + 1:]
        text = "".join(lines)
    else:
        vbq_idx = next((i for i, l in enumerate(lines) if l.lstrip().startswith("'vbq':")), None)
        if vbq_idx is None:
            raise SystemExit("symbols_v.yaml 里没找到 'vbq' 表情组，请手工确认文件是否完整。")
        text = "".join(lines[:vbq_idx] + [region] + lines[vbq_idx + 1:])

    # 在索引 vhelp / vlist 里补上新增分组
    for key in ("vhelp", "vlist"):
        pattern = re.compile(r"^(\s*'%s': \[)([^\]]*)(\])" % key, re.M)
        m = pattern.search(text)
        if not m:
            continue
        if "vemj(" in m.group(2):
            continue
        text = text[:m.start(2)] + m.group(2) + "," + INDEX_ADD + text[m.end(2):]
    return text


def revert(text):
    lines = text.splitlines(keepends=True)
    begin_idx = next((i for i, l in enumerate(lines) if BEGIN.strip() in l), None)
    end_idx = next((i for i, l in enumerate(lines) if END.strip() in l), None)
    if begin_idx is None or end_idx is None:
        print("没有找到注入的 emoji 区块，无需还原。")
        return text
    lines = lines[:begin_idx] + ["  'vbq': [ ☻, ☺, ☹ ]\n"] + lines[end_idx + 1:]
    text = "".join(lines)
    for key in ("vhelp", "vlist"):
        text = text.replace("," + INDEX_ADD, "")
    return text


def main(argv=None):
    parser = argparse.ArgumentParser(description="向 symbols_v.yaml 注入完整 emoji 符号组")
    parser.add_argument("--revert", action="store_true", help="还原为原版表情组")
    args = parser.parse_args(argv)

    if not os.path.exists(SYMBOLS):
        raise SystemExit("找不到 symbols_v.yaml，请确认当前是 Rime 用户目录的上级结构。")

    with open(SYMBOLS, "r", encoding="utf-8") as fp:
        text = fp.read()

    new_text = revert(text) if args.revert else inject(text)
    if new_text == text:
        print("symbols_v.yaml 无需改动。")
        return 0

    with open(SYMBOLS, "w", encoding="utf-8", newline="\n") as fp:
        fp.write(new_text)

    if args.revert:
        print("已还原 symbols_v.yaml 的原版表情组。")
    else:
        print("已注入 emoji 分组：vbq（表情）、vsh（手势/人物）、vemj（常用 emoji）。")
    print("重新部署后生效；用法：在中文输入状态输入 vbq / vsh / vemj 浏览候选。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
