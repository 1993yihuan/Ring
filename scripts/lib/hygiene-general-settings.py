#!/usr/bin/env python3
"""General Settings, SettingsToggleRow, and Haptic copy parity guardrails.

Checks:
1. Blocks stale haptic copy (`触控板轻微震动反馈`) across README.md, RingStrings+*.swift,
   and SettingsRootView.swift.
2. Enforces `SettingsToggleRow` reuse inside `GeneralSettingsPage` (forbids hand-rolled
   `.toggleStyle(.switch)` inside GeneralSettingsPage) and verifies `SettingsToggleRow`
   retains `.accessibilityLabel(title)` in SettingsTheme.swift.
3. Extracts every `general*Title` localization key referenced inside `GeneralSettingsPage`
   (excluding `generalHeadingTitle`) and verifies both its Chinese (`「<zh>」`) and English
   (`**<en>**`) titles are documented in README.md and README.en.md.
4. Keeps haptic row title / toggle / accessibilityLabel synced and requires outer-arc
   wording (`外弧` in zh, `outer-arc` or `outer arc` in en) in its subtitle.

Prints one Chinese violation line per issue to stdout.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

STALE_HAPTIC_COPY = "触控板轻微震动反馈"


def strip_swift_comments(src: str) -> str:
    out: list[str] = []
    i = 0
    n = len(src)
    in_str = False
    esc = False
    while i < n:
        ch = src[i]
        if in_str:
            out.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
            i += 1
            continue
        if ch == "/" and i + 1 < n and src[i + 1] == "/":
            nl = src.find("\n", i)
            if nl == -1:
                break
            out.append("\n")
            i = nl + 1
            continue
        if ch == "/" and i + 1 < n and src[i + 1] == "*":
            end = src.find("*/", i + 2)
            if end == -1:
                break
            out.append("\n" * src[i : end + 2].count("\n"))
            i = end + 2
            continue
        if ch == '"':
            in_str = True
        out.append(ch)
        i += 1
    return "".join(out)


def extract_brace_block(src: str, open_brace_idx: int) -> str | None:
    depth = 0
    in_str = False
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
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                if depth == 0:
                    return src[open_brace_idx + 1 : i]
        i += 1
    return None


def extract_string_field(block: str, field: str) -> str:
    m = re.search(rf'\b{field}\s*:\s*"', block)
    if not m:
        return ""
    s = block[m.end() :]
    out: list[str] = []
    esc = False
    for ch in s:
        if esc:
            out.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == '"':
            break
        else:
            out.append(ch)
    return "".join(out)


def parse_localized_pairs(ringcore_dir: Path) -> dict[str, tuple[str, str]]:
    pairs: dict[str, tuple[str, str]] = {}
    if not ringcore_dir.is_dir():
        return pairs
    for path in sorted(ringcore_dir.glob("RingStrings+*.swift")):
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        current_key: str | None = None
        buf: list[str] = []

        def flush() -> None:
            nonlocal current_key, buf
            if current_key is not None:
                block = "\n".join(buf)
                zh = extract_string_field(block, "zh")
                en = extract_string_field(block, "en")
                if zh or en:
                    pairs[current_key] = (zh, en)
            current_key = None
            buf = []

        for line in lines:
            m = re.match(r"^\s*case\s+\.([A-Za-z0-9_]+)\s*:", line)
            if m:
                flush()
                current_key = m.group(1)
                buf = [line]
            elif current_key is not None:
                if re.match(r"^\s*\}\s*$", line):
                    flush()
                else:
                    buf.append(line)
        flush()
    return pairs


def extract_paren_call(src: str, open_paren_idx: int) -> str | None:
    depth = 0
    in_str = False
    esc = False
    i = open_paren_idx
    n = len(src)
    while i < n:
        ch = src[i]
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
                if depth == 0:
                    return src[open_paren_idx + 1 : i]
        i += 1
    return None


def check_haptic_in_settings(
    settings_code: str,
    pairs: dict[str, tuple[str, str]],
    readme_text: str | None,
    readme_en_text: str | None,
    already_checked_title_keys: set[str],
) -> None:
    if "model.hapticFeedbackEnabled" not in settings_code:
        return

    # 1. Preferred pattern: SettingsToggleRow(titleKey: ..., subtitleKey: ..., isOn: ... model.hapticFeedbackEnabled ...)
    for m in re.finditer(r"\bSettingsToggleRow\s*\(", settings_code):
        call_body = extract_paren_call(settings_code, m.end() - 1)
        if call_body is None or "model.hapticFeedbackEnabled" not in call_body:
            continue
        title_key_m = re.search(r"\btitleKey\s*:\s*(?:RingSettingsStringKey)?\.([A-Za-z0-9_]+)", call_body)
        sub_key_m = re.search(r"\bsubtitleKey\s*:\s*(?:RingSettingsStringKey)?\.([A-Za-z0-9_]+)", call_body)
        if title_key_m:
            tkey = title_key_m.group(1)
            zh_title, en_title = pairs.get(tkey, ("", ""))
            if tkey not in already_checked_title_keys:
                if not zh_title:
                    print(f"未能从 RingStrings+*.swift 解析触感标题 key「{tkey}」的中文文案")
                elif readme_text is not None and f"「{zh_title}」" not in readme_text:
                    print(f"README.md 缺少与 SettingsRootView.swift 一致的触感设置项「{zh_title}」")
                if not en_title:
                    print(f"未能从 RingStrings+*.swift 解析触感标题 key「{tkey}」的英文文案")
                elif readme_en_text is not None and f"**{en_title}**" not in readme_en_text:
                    print(f"README.en.md 缺少与 SettingsRootView.swift 一致的英文触感设置项「{en_title}」")
        if sub_key_m:
            skey = sub_key_m.group(1)
            zh_sub, en_sub = pairs.get(skey, ("", ""))
            if "外弧" not in zh_sub:
                print(
                    "Sources/RingApp/SettingsRootView.swift 中触感设置中文副标题缺少外弧文件夹子项说明"
                    f"（期望包含「外弧」，实际={zh_sub}）"
                )
            en_sub_lower = en_sub.lower()
            if "outer-arc" not in en_sub_lower and "outer arc" not in en_sub_lower:
                print(
                    "Sources/RingApp/SettingsRootView.swift 中触感设置英文副标题缺少外弧说明"
                    f"（期望包含 outer-arc 或 outer arc，实际={en_sub}）"
                )
        else:
            print("Sources/RingApp/SettingsRootView.swift 中触感设置 SettingsToggleRow 缺少 subtitleKey")
        return

    # 2. Fallback for legacy/hand-rolled Toggle rows (also preserves synthetic regression tests)
    lines = settings_code.splitlines()
    haptic_idx = next((idx for idx, ln in enumerate(lines) if "model.hapticFeedbackEnabled" in ln), -1)
    if haptic_idx < 0:
        return

    start = max(0, haptic_idx - 18)
    for i in range(haptic_idx - 1, start - 1, -1):
        if re.search(r"HStack\s*\(|Rectangle\s*\(", lines[i]):
            start = i
            break

    heading = ""
    heading_key = ""
    subtitle_key = ""
    has_outer_arc = False
    for ln in lines[start:haptic_idx]:
        km = re.search(r"Text\(RingLocalization\.text\((?:RingSettingsStringKey)?\.([A-Za-z0-9_]+)\)", ln)
        if km:
            if not heading_key:
                heading_key = km.group(1)
            elif not subtitle_key:
                subtitle_key = km.group(1)
        if not heading:
            qm = re.search(r'Text\("([^"]+)"', ln)
            if qm:
                heading = qm.group(1)
        if "外弧" in ln:
            has_outer_arc = True

    toggle_key = ""
    toggle_label = ""
    a11y_key = ""
    a11y_label = ""
    for ln in lines[haptic_idx + 1 : min(len(lines), haptic_idx + 13)]:
        if not toggle_key:
            km = re.search(r"Text\(RingLocalization\.text\((?:RingSettingsStringKey)?\.([A-Za-z0-9_]+)\)", ln)
            if km:
                toggle_key = km.group(1)
        if not toggle_label:
            qm = re.search(r'Text\("([^"]+)"', ln)
            if qm:
                toggle_label = qm.group(1)
        if not a11y_key:
            km = re.search(
                r"\.accessibilityLabel\(RingLocalization\.text\((?:RingSettingsStringKey)?\.([A-Za-z0-9_]+)\)",
                ln,
            )
            if km:
                a11y_key = km.group(1)
        if not a11y_label:
            qm = re.search(r'\.accessibilityLabel\("([^"]+)"', ln)
            if qm:
                a11y_label = qm.group(1)

    if heading_key or toggle_key or a11y_key:
        if not heading_key or heading_key != toggle_key or heading_key != a11y_key:
            print(
                "Sources/RingApp/SettingsRootView.swift 中触感设置的标题、Toggle 文案与 accessibilityLabel "
                f"本地化 key 不一致（heading={heading_key}, toggle={toggle_key}, a11y={a11y_key}）"
            )
        zh_title, en_title = pairs.get(heading_key, ("", ""))
        if heading_key and heading_key not in already_checked_title_keys:
            if not zh_title:
                print(f"未能从 RingStrings+*.swift 解析触感标题 key「{heading_key}」的中文文案")
            elif readme_text is not None and f"「{zh_title}」" not in readme_text:
                print(f"README.md 缺少与 SettingsRootView.swift 一致的触感设置项「{zh_title}」")
            if not en_title:
                print(f"未能从 RingStrings+*.swift 解析触感标题 key「{heading_key}」的英文文案")
            elif readme_en_text is not None and f"**{en_title}**" not in readme_en_text:
                print(f"README.en.md 缺少与 SettingsRootView.swift 一致的英文触感设置项「{en_title}」")
        zh_sub, en_sub = pairs.get(subtitle_key, ("", ""))
        if not subtitle_key or "外弧" not in zh_sub:
            print(
                "Sources/RingApp/SettingsRootView.swift 中触感设置中文副标题缺少外弧文件夹子项说明"
                f"（期望包含「外弧」，实际={zh_sub}）"
            )
        en_sub_lower = en_sub.lower()
        if "outer-arc" not in en_sub_lower and "outer arc" not in en_sub_lower:
            print(
                "Sources/RingApp/SettingsRootView.swift 中触感设置英文副标题缺少外弧说明"
                f"（期望包含 outer-arc 或 outer arc，实际={en_sub}）"
            )
    else:
        if not heading or heading != toggle_label or heading != a11y_label:
            print(
                "Sources/RingApp/SettingsRootView.swift 中触感设置的标题、Toggle 文案与 accessibilityLabel "
                f"不一致（heading={heading}, toggle={toggle_label}, a11y={a11y_label}）"
            )
        if not has_outer_arc:
            print("Sources/RingApp/SettingsRootView.swift 中触感设置副标题缺少外弧文件夹子项说明（期望包含「外弧」）")
        if heading and readme_text is not None and f"「{heading}」" not in readme_text:
            print(f"README.md 缺少与 SettingsRootView.swift 一致的触感设置项「{heading}」")


def main() -> int:
    if len(sys.argv) != 4:
        print(
            "usage: hygiene-general-settings.py <SourcesDir> <README.md> <README.en.md>",
            file=sys.stderr,
        )
        return 1

    sources_dir = Path(sys.argv[1])
    readme_path = Path(sys.argv[2])
    readme_en_path = Path(sys.argv[3])

    readme_text = readme_path.read_text(encoding="utf-8") if readme_path.is_file() else None
    readme_en_text = readme_en_path.read_text(encoding="utf-8") if readme_en_path.is_file() else None

    if readme_text is not None and STALE_HAPTIC_COPY in readme_text:
        print(f"README.md 仍包含过时文案「{STALE_HAPTIC_COPY}」，请同步当前切档触感设置名称")

    ringcore_dir = sources_dir / "RingCore"
    if ringcore_dir.is_dir():
        for path in sorted(ringcore_dir.glob("RingStrings+*.swift")):
            if STALE_HAPTIC_COPY in path.read_text(encoding="utf-8"):
                print(
                    f"Sources/RingCore/RingStrings+*.swift 仍包含过时文案「{STALE_HAPTIC_COPY}」，请同步当前切档触感文案"
                )
                break

    # Verify SettingsToggleRow keeps accessibilityLabel wired to title.
    theme_file = sources_dir / "RingApp" / "SettingsTheme.swift"
    if theme_file.is_file():
        theme_code = strip_swift_comments(theme_file.read_text(encoding="utf-8"))
        tr_match = re.search(r"\bstruct\s+SettingsToggleRow\b[^{]*\{", theme_code)
        if tr_match:
            tr_body = extract_brace_block(theme_code, tr_match.end() - 1) or ""
            if ".accessibilityLabel(title)" not in tr_body:
                print("Sources/RingApp/SettingsTheme.swift 中 SettingsToggleRow 缺少 .accessibilityLabel(title)")

    settings_file = sources_dir / "RingApp" / "SettingsRootView.swift"
    if not settings_file.is_file():
        return 0

    raw_settings = settings_file.read_text(encoding="utf-8")
    if STALE_HAPTIC_COPY in raw_settings:
        print(f"Sources/RingApp/SettingsRootView.swift 仍包含过时文案「{STALE_HAPTIC_COPY}」，请同步当前切档触感文案")

    settings_code = strip_swift_comments(raw_settings)
    pairs = parse_localized_pairs(ringcore_dir)

    checked_title_keys: set[str] = set()
    gp_match = re.search(r"\bstruct\s+GeneralSettingsPage\b[^{]*\{", settings_code)
    if gp_match:
        gp_body = extract_brace_block(settings_code, gp_match.end() - 1)
        if gp_body is None:
            print("Sources/RingApp/SettingsRootView.swift 中 GeneralSettingsPage 花括号未闭合")
            return 0

        if re.search(r"\.toggleStyle\s*\(\s*\.switch\s*\)", gp_body):
            print(
                "Sources/RingApp/SettingsRootView.swift 中 GeneralSettingsPage 禁止手写 .toggleStyle(.switch)，"
                "请统一复用 SettingsToggleRow"
            )

        title_keys: list[str] = []
        seen: set[str] = set()
        for km in re.finditer(r"(?:RingSettingsStringKey)?\.(general[A-Za-z0-9_]*Title)\b", gp_body):
            key = km.group(1)
            if key == "generalHeadingTitle" or key in seen:
                continue
            seen.add(key)
            title_keys.append(key)

        if not title_keys:
            print("未能从 Sources/RingApp/SettingsRootView.swift 的 GeneralSettingsPage 解析出任何通用设置项标题 key")
        else:
            for key in title_keys:
                checked_title_keys.add(key)
                zh_title, en_title = pairs.get(key, ("", ""))
                if not zh_title:
                    print(f"未能从 RingStrings+*.swift 解析通用设置标题 key「{key}」的中文文案")
                elif readme_text is not None and f"「{zh_title}」" not in readme_text:
                    print(f"README.md 缺少与 GeneralSettingsPage 一致的通用设置项「{zh_title}」（key={key}）")
                if not en_title:
                    print(f"未能从 RingStrings+*.swift 解析通用设置标题 key「{key}」的英文文案")
                elif readme_en_text is not None and f"**{en_title}**" not in readme_en_text:
                    print(f"README.en.md 缺少与 GeneralSettingsPage 一致的英文通用设置项「{en_title}」（key={key}）")

    check_haptic_in_settings(settings_code, pairs, readme_text, readme_en_text, checked_title_keys)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
