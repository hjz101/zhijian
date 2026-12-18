#!/usr/bin/env python3
"""Build MIT-licensed Simplified Chinese Rime source files.

Downloads mozillazg/pinyin-data (pinyin.txt, MIT) and
mozillazg/phrase-pinyin-data (pinyin.txt, MIT), strips tone marks (mapping ü -> v),
filters to GB2312 Simplified Chinese characters and phrases, assigns baseline
frequency weights, and emits default.yaml, freekey_pinyin.schema.yaml, and
freekey_pinyin.dict.yaml.
"""

from __future__ import annotations

import argparse
import os
import sys
import unicodedata
import urllib.request
from pathlib import Path

CHAR_PINYIN_URL = "https://raw.githubusercontent.com/mozillazg/pinyin-data/master/pinyin.txt"
PHRASE_PINYIN_URL = "https://raw.githubusercontent.com/mozillazg/phrase-pinyin-data/master/pinyin.txt"
CHAR_LICENSE_URL = "https://raw.githubusercontent.com/mozillazg/pinyin-data/master/LICENSE"
PHRASE_LICENSE_URL = "https://raw.githubusercontent.com/mozillazg/phrase-pinyin-data/master/LICENSE"

# High-frequency Simplified Chinese characters ranked descending so common
# single-syllable inputs (e.g. "ni", "hao", "wo", "de") put everyday chars first.
TOP_CHARS = (
    "的一是不了在人有我他这个们中来上大为和国地到以说时要就出会可也你对生能而子那得于着下自之年过发后作里用道行所然家种事成方多经么去法学如都同现当没动面起看定天分还进好小部其些主样理心她本前开但因只从想实日军者意无力它与长把机十民第公此已工使情明性知全三又关点正业外将两高间由问很最重并物手应战向头文体政美相见被利什二等产或新己制身果加西斯月话合回特代内信表化老给世位次度门任常先海通教儿原东声提立及比员解水名真论处走义各入几口认条平系气题活尔更别打女变四神总何电数安少报才结反受目太量再感建务做接必场件计管期市直德资命山金指克许统区保至队形社便空决治展马科司五基眼书非则听白却界达光放强即像难且权思王象完设式色路记南品住告类求据程北边死张该交规万取拉格望觉术领共确传师观清今切院让识带场神"
    "吗呢吧啊哦嗯呀啦嘛哪谁啥咋干啥找回走跑吃喝睡玩买花钱爱喜欢想念忘记告诉听懂看清楚明白觉得认为知道应该需要可能必须准备开始结束继续完成改变影响支持帮助保护提供选择决定注意发现出现发生增加减少提高降低保持控制管理研究开发设计工作学习生活问题方法结果原因关系情况条件环境时间地方城市国家世界公司朋友家人孩子老师学生医生手机电脑键盘输入法网络消息语音视频图片文件设置"
)

# Extra boost for everyday phrases already present in mozillazg/phrase-pinyin-data.
TOP_PHRASE_BOOST: dict[str, int] = {
    "你好": 2000,
    "我们": 1800,
    "你们": 1500,
    "他们": 1500,
    "可以": 1700,
    "中国": 1600,
    "北京": 1300,
    "上海": 1300,
    "没有": 1600,
    "什么": 1600,
    "因为": 1400,
    "所以": 1400,
    "如果": 1400,
    "但是": 1400,
    "已经": 1300,
    "现在": 1300,
    "时候": 1300,
    "自己": 1300,
    "知道": 1300,
    "觉得": 1200,
    "不是": 1300,
    "还是": 1200,
    "就是": 1200,
    "这个": 1400,
    "那个": 1200,
    "一个": 1600,
    "一下": 1200,
    "一样": 1200,
    "一直": 1100,
    "一起": 1100,
    "怎么": 1300,
    "为什么": 1200,
    "应该": 1200,
    "需要": 1200,
    "非常": 1100,
    "比较": 1000,
    "开始": 1100,
    "工作": 1200,
    "朋友": 1100,
    "地方": 1100,
    "时间": 1200,
    "问题": 1200,
    "方法": 1000,
}

DEFAULT_YAML = """\
# FreeKey default Rime configuration (no Lua / OpenCC)
config_version: "1.0"

schema_list:
  - schema: freekey_pinyin

menu:
  page_size: 9

switcher:
  caption: "方案"
  hotkeys: []

ascii_composer:
  good_old_caps_lock: true
  switch_key:
    Shift_L: noop
    Shift_R: noop
    Control_L: noop
    Control_R: noop
    Caps_Lock: clear

key_binder:
  bindings:
    - { when: has_menu, accept: minus, send: Page_Up }
    - { when: has_menu, accept: equal, send: Page_Down }
"""

SCHEMA_YAML = """\
# FreeKey Simplified Pinyin schema
# Pure script_translator + punctuator (zero OpenCC / Lua dependencies).

schema:
  schema_id: freekey_pinyin
  name: 自由拼音
  version: "1.0"
  author:
    - FreeKey
  description: |
    Lightweight Simplified Chinese Pinyin schema built exclusively from
    MIT-licensed mozillazg/pinyin-data and mozillazg/phrase-pinyin-data.

switches:
  - name: ascii_mode
    reset: 0
    states: [中文, 英文]
  - name: full_shape
    reset: 0
    states: [半角, 全角]
  - name: ascii_punct
    reset: 0
    states: [，。, ",."]

engine:
  processors:
    - ascii_composer
    - recognizer
    - key_binder
    - speller
    - punctuator
    - selector
    - navigator
    - express_editor
  segmentors:
    - ascii_segmentor
    - matcher
    - abc_segmentor
    - punct_segmentor
    - fallback_segmentor
  translators:
    - punct_translator
    - script_translator

speller:
  alphabet: zyxwvutsrqponmlkjihgfedcba
  delimiter: " '"
  algebra:
    - abbrev/^([a-z]).+$/$1/
    - abbrev/^([zcs]h).+$/$1/
    - derive/^([nl])ve$/$1ue/
    - derive/^([jqxy])u/$1v/

translator:
  dictionary: freekey_pinyin
  prism: freekey_pinyin
  enable_user_dict: true
  enable_sentence: true
  enable_encoder: false
  encode_commit_history: false
  max_phrase_length: 7
  preedit_format:
    - xform/([nl])v/$1ü/
    - xform/([nl])ue/$1üe/
    - xform/([jqxy])v/$1u/

punctuator:
  half_shape:
    ",": "，"
    ".": "。"
    "<": "《"
    ">": "》"
    "/": "、"
    "?": "？"
    ";": "；"
    ":": "："
    "'": { pair: [ "‘", "’" ] }
    '"': { pair: [ "“", "”" ] }
    "\\\\": "、"
    "|": "｜"
    "`": "·"
    "~": "～"
    "!": "！"
    "@": "@"
    "#": "#"
    "%": "%"
    "^": "……"
    "&": "&"
    "*": "*"
    "(": "（"
    ")": "）"
    "-": "-"
    "_": "——"
    "+": "+"
    "=": "="
    "[": "【"
    "]": "】"
    "{": "「"
    "}": "」"
  full_shape:
    ",": "，"
    ".": "。"
    "<": "《"
    ">": "》"
    "/": "、"
    "?": "？"
    ";": "；"
    ":": "："
    "'": { pair: [ "‘", "’" ] }
    '"': { pair: [ "“", "”" ] }
    "!": "！"
    "(": "（"
    ")": "）"
    "[": "【"
    "]": "】"
    "{": "｛"
    "}": "｝"

key_binder:
  import_preset: default

recognizer:
  patterns:
    email: "^[A-Za-z][-_.0-9A-Za-z]*@.*$"
    url: "^(www[.]|https?:|ftp[.:]|mailto:|file:).*$"
"""


def download_if_missing(url: str, dest: Path) -> Path:
    if dest.exists() and dest.stat().st_size > 0:
        return dest
    dest.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(url, headers={"User-Agent": "FreeKey-DictBuilder/1.0"})
    with urllib.request.urlopen(req, timeout=60) as resp:
        data = resp.read()
    dest.write_bytes(data)
    return dest


def strip_tones(syllable: str) -> str:
    s = syllable.strip().lower()
    s = s.translate(str.maketrans({"ü": "v", "ǖ": "v", "ǘ": "v", "ǚ": "v", "ǜ": "v"}))
    nfd = unicodedata.normalize("NFD", s)
    out: list[str] = []
    i = 0
    while i < len(nfd):
        ch = nfd[i]
        if ch == "u" and i + 1 < len(nfd) and nfd[i + 1] == "\u0308":
            out.append("v")
            i += 2
            continue
        if not unicodedata.combining(ch):
            out.append(ch)
        i += 1
    return "".join(out)


def gb2312_tier(text: str) -> int:
    """Return 1 for GB2312 Level-1-only, 2 for GB2312 Level-1+2, 0 otherwise."""
    try:
        encoded = text.encode("gb2312")
    except UnicodeEncodeError:
        return 0
    if len(encoded) % 2 != 0:
        return 0
    tier = 1
    for i in range(0, len(encoded), 2):
        lead = encoded[i]
        if 0xB0 <= lead <= 0xD7:
            continue
        if 0xD8 <= lead <= 0xF7:
            tier = 2
            continue
        return 0
    return tier


def build_char_weights() -> dict[str, int]:
    seen: dict[str, int] = {}
    base = 1000
    step = 0
    for ch in TOP_CHARS:
        if ch in seen:
            continue
        seen[ch] = max(200, base - step * 3)
        step += 1
    return seen


def parse_chars(path: Path) -> dict[tuple[str, str], int]:
    weights = build_char_weights()
    entries: dict[tuple[str, str], int] = {}
    with path.open(encoding="utf-8") as f:
        for raw in f:
            line = raw.split("#", 1)[0].strip()
            if not line or ":" not in line:
                continue
            code_part, py_part = line.split(":", 1)
            code_part = code_part.strip()
            if not code_part.startswith("U+"):
                continue
            ch = chr(int(code_part[2:], 16))
            tier = gb2312_tier(ch)
            if tier == 0:
                continue
            default_weight = 120 if tier == 1 else 20
            char_weight = weights.get(ch, default_weight)
            for idx, py in enumerate(py_part.split(",")):
                syllable = strip_tones(py)
                if not syllable or not syllable.isascii() or not syllable.isalpha():
                    continue
                # Slight preference for the primary reading listed first.
                reading_weight = max(1, char_weight - min(idx * 15, char_weight // 3))
                key = (ch, syllable)
                if reading_weight > entries.get(key, 0):
                    entries[key] = reading_weight
    return entries


def parse_phrases(path: Path, max_len: int = 4) -> dict[tuple[str, str], int]:
    entries: dict[tuple[str, str], int] = {}
    with path.open(encoding="utf-8") as f:
        for raw in f:
            line = raw.split("#", 1)[0].strip()
            if not line or ":" not in line:
                continue
            word, py_part = line.split(":", 1)
            word = word.strip()
            if len(word) < 2 or len(word) > max_len:
                continue
            tier = gb2312_tier(word)
            if tier == 0:
                continue
            syllables = [strip_tones(tok) for tok in py_part.split()]
            if len(syllables) != len(word):
                continue
            if not all(s and s.isascii() and s.isalpha() for s in syllables):
                continue
            joined = " ".join(syllables)
            if word in TOP_PHRASE_BOOST:
                weight = TOP_PHRASE_BOOST[word]
            elif len(word) == 2:
                weight = 100 if tier == 1 else 30
            elif len(word) == 3:
                weight = 60 if tier == 1 else 20
            else:
                weight = 35 if tier == 1 else 10
            key = (word, joined)
            if weight > entries.get(key, 0):
                entries[key] = weight
    return entries


def write_dict_yaml(dest: Path, chars: dict[tuple[str, str], int], phrases: dict[tuple[str, str], int]) -> None:
    lines = [
        "# Rime dictionary: FreeKey Simplified Pinyin (MIT data sources)",
        "# - mozillazg/pinyin-data (MIT)",
        "# - mozillazg/phrase-pinyin-data (MIT)",
        "---",
        "name: freekey_pinyin",
        'version: "1.0"',
        "sort: by_weight",
        "use_preset_vocabulary: false",
        "...",
        "",
    ]
    all_items = list(chars.items()) + list(phrases.items())
    # Deterministic order: higher weight first, then pinyin, then text.
    all_items.sort(key=lambda kv: (-kv[1], kv[0][1], kv[0][0]))
    for (text, pinyin), weight in all_items:
        lines.append(f"{text}\t{pinyin}\t{weight}")
    dest.write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_license_archive(dest: Path, char_license: Path, phrase_license: Path) -> None:
    content = (
        "# FreeKey Pinyin Dictionary MIT Licenses\n\n"
        "## mozillazg/pinyin-data\n\n"
        f"Source: {CHAR_PINYIN_URL}\n\n"
        "```text\n"
        + char_license.read_text(encoding="utf-8").strip()
        + "\n```\n\n"
        "## mozillazg/phrase-pinyin-data\n\n"
        f"Source: {PHRASE_PINYIN_URL}\n\n"
        "```text\n"
        + phrase_license.read_text(encoding="utf-8").strip()
        + "\n```\n"
    )
    dest.write_text(content, encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description="Build MIT-licensed Rime Simplified Pinyin source files.")
    parser.add_argument("--out", required=True, help="Output directory for Rime YAML source files")
    parser.add_argument("--cache", default="/tmp/freekey_dict_cache", help="Cache directory for downloaded sources")
    parser.add_argument("--max-phrase-len", type=int, default=4, help="Maximum phrase length in characters")
    parser.add_argument("--write-licenses", help="Optional path to write fetched MIT license archive markdown")
    args = parser.parse_args()

    out_dir = Path(args.out)
    cache_dir = Path(args.cache)
    out_dir.mkdir(parents=True, exist_ok=True)

    char_file = download_if_missing(CHAR_PINYIN_URL, cache_dir / "char_pinyin.txt")
    phrase_file = download_if_missing(PHRASE_PINYIN_URL, cache_dir / "phrase_pinyin.txt")

    if args.write_licenses:
        char_lic = download_if_missing(CHAR_LICENSE_URL, cache_dir / "char_LICENSE.txt")
        phrase_lic = download_if_missing(PHRASE_LICENSE_URL, cache_dir / "phrase_LICENSE.txt")
        write_license_archive(Path(args.write_licenses), char_lic, phrase_lic)

    chars = parse_chars(char_file)
    phrases = parse_phrases(phrase_file, max_len=args.max_phrase_len)

    (out_dir / "default.yaml").write_text(DEFAULT_YAML, encoding="utf-8")
    (out_dir / "freekey_pinyin.schema.yaml").write_text(SCHEMA_YAML, encoding="utf-8")
    write_dict_yaml(out_dir / "freekey_pinyin.dict.yaml", chars, phrases)

    print(
        f"Generated Rime sources in {out_dir}: "
        f"{len(chars)} char readings, {len(phrases)} phrase readings, "
        f"dict={os.path.getsize(out_dir / 'freekey_pinyin.dict.yaml')} bytes"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
