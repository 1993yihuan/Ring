#!/usr/bin/env python3
"""Website i18n parity guardrail for Ring.

Checks:
1. website/index.html has no bare Chinese `title="..."` attributes lacking `data-i18n-title`.
2. When `data-i18n-title` is used in HTML, website/app.js handles it.
3. Top-level keys in I18N.zh and I18N.en match exactly, and every key referenced by
   data-i18n / data-i18n-aria-label / data-i18n-title exists in both dictionaries.

Prints one Chinese violation line per issue to stdout.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path


def extract_object_body(src: str, open_brace_idx: int) -> str | None:
    depth = 0
    in_str: str | None = None
    esc = False
    i = open_brace_idx
    n = len(src)
    while i < n:
        ch = src[i]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
        else:
            if ch == "/" and i + 1 < n and src[i + 1] == "/":
                nl = src.find("\n", i)
                i = n if nl == -1 else nl
                continue
            if ch == "/" and i + 1 < n and src[i + 1] == "*":
                end = src.find("*/", i + 2)
                i = n if end == -1 else end + 2
                continue
            if ch in ("'", '"'):
                in_str = ch
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    return src[open_brace_idx + 1 : i]
        i += 1
    return None


def extract_top_level_keys(body: str) -> set[str]:
    keys: set[str] = set()
    depth = 0
    in_str: str | None = None
    esc = False
    expect_key = True
    i = 0
    n = len(body)
    while i < n:
        ch = body[i]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
            i += 1
            continue
        if ch == "/" and i + 1 < n and body[i + 1] == "/":
            nl = body.find("\n", i)
            i = n if nl == -1 else nl + 1
            continue
        if ch == "/" and i + 1 < n and body[i + 1] == "*":
            end = body.find("*/", i + 2)
            i = n if end == -1 else end + 2
            continue
        if ch in ("'", '"'):
            in_str = ch
            expect_key = False
            i += 1
            continue
        if depth == 0 and expect_key and ch not in (" ", "\t", "\r", "\n"):
            km = re.match(r"([A-Za-z_][A-Za-z0-9_]*)[ \t]*:", body[i:])
            if km:
                keys.add(km.group(1))
                i += km.end()
                expect_key = False
                continue
        if ch in ("{", "(", "["):
            depth += 1
        elif ch in ("}", ")", "]"):
            depth = max(0, depth - 1)
        elif depth == 0 and ch == ",":
            expect_key = True
        i += 1
    return keys


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: hygiene-website-i18n.py <website/index.html> <website/app.js>", file=sys.stderr)
        return 1

    html_path = Path(sys.argv[1])
    js_path = Path(sys.argv[2])
    if not html_path.is_file() or not js_path.is_file():
        return 0

    html = html_path.read_text(encoding="utf-8")
    js = js_path.read_text(encoding="utf-8")

    for m in re.finditer(r"<[A-Za-z][^>]*>", html, re.S):
        tag = m.group(0)
        tm = re.search(r'\btitle="([^"]*)"', tag)
        if tm and re.search(r"[\u4e00-\u9fff]", tm.group(1)):
            if not re.search(r'\bdata-i18n-title="[^"]+"', tag):
                print(
                    f"website/index.html 存在未接入双语切换的中文 title 属性「{tm.group(1)}」，"
                    "请补充 data-i18n-title 并同步至 website/app.js"
                )

    referenced_keys: set[str] = set()
    has_i18n_title = False
    for attr in ("data-i18n", "data-i18n-aria-label", "data-i18n-title"):
        for km in re.finditer(rf'\b{attr}="([^"]+)"', html):
            referenced_keys.add(km.group(1))
            if attr == "data-i18n-title":
                has_i18n_title = True

    if has_i18n_title and "data-i18n-title" not in js:
        print("website/app.js 未处理 [data-i18n-title] 属性，切换英文后悬停提示不会生效")

    i18n_match = re.search(r"\bI18N\s*=\s*\{", js)
    if not i18n_match:
        print("website/app.js 未找到 I18N 双语字典定义")
        return 0

    i18n_body = extract_object_body(js, i18n_match.end() - 1)
    if i18n_body is None:
        print("website/app.js 中 I18N 字典花括号未闭合")
        return 0

    lang_keys: dict[str, set[str]] = {}
    for lang in ("zh", "en"):
        lm = re.search(rf"(?:^|\n)[ \t]*{lang}[ \t]*:[ \t]*\{{", i18n_body)
        if not lm:
            print(f"website/app.js 的 I18N 缺少「{lang}」语言表")
            continue
        lbody = extract_object_body(i18n_body, lm.end() - 1)
        if lbody is None:
            print(f"website/app.js 的 I18N.{lang} 花括号未闭合")
            continue
        lang_keys[lang] = extract_top_level_keys(lbody)

    if "zh" in lang_keys and "en" in lang_keys:
        missing_in_en = sorted(lang_keys["zh"] - lang_keys["en"])
        missing_in_zh = sorted(lang_keys["en"] - lang_keys["zh"])
        if missing_in_en:
            print(f"website/app.js 的 I18N.en 缺少词条键：{', '.join(missing_in_en)}")
        if missing_in_zh:
            print(f"website/app.js 的 I18N.zh 缺少词条键：{', '.join(missing_in_zh)}")
        missing_from_dict = sorted(
            k for k in referenced_keys if k not in lang_keys["zh"] or k not in lang_keys["en"]
        )
        if missing_from_dict:
            print(
                "website/index.html 引用了未在 I18N.zh/en 同时定义的词条键："
                f"{', '.join(missing_from_dict)}"
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
