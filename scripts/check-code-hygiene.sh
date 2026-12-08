#!/bin/bash
# Enforces four architectural guardrails so codebase weeds cannot grow back:
#   1. RingCore framework boundary: only approved core frameworks are allowed, and
#      AppKit usage is frozen to the existing 3-file allowlist (never SwiftUI).
#   2. Single-file line-count ratchet: new/regular Swift files stay <= 800 lines,
#      and legacy large files have explicit ceilings that may only go down.
#   3. Shared ring material theme: warm ceramic plate palette stays exclusively in
#      Sources/RingApp/RingMaterialTheme.swift instead of being duplicated across views.
#   4. SlotAction <-> README.md doc sync: every SlotAction case in Configuration.swift
#      must be mapped here and documented in README.md.
#
# Exits 2 on any violation.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCES_DIR="${RING_SOURCES_DIR:-$ROOT/Sources}"
TESTS_DIR="${RING_TESTS_DIR:-$ROOT/Tests}"
README_PATH="${RING_README_PATH:-$ROOT/README.md}"

DEFAULT_MAX_LINES=800
violations=0

violation() {
    echo "代码卫生门禁失败：$1" >&2
    violations=$((violations + 1))
}

# Explicit ceilings for legacy large files (ratchet: shrink over time, never grow).
max_lines_for() {
    local rel="$1"
    case "$rel" in
        Sources/RingApp/RingPreviewHostView.swift) echo 1050 ;;
        Sources/RingApp/AppCoordinator.swift)      echo 1045 ;;
        Sources/RingApp/QuickAppPickerView.swift)  echo 1125 ;;
        Tests/RingCoreTests/TriggerTests.swift)    echo 915 ;;
        Tests/RingCoreTests/RingCoreTests.swift)   echo 3255 ;;
        *)                                         echo "$DEFAULT_MAX_LINES" ;;
    esac
}

# Approved frameworks for RingCore. AppKit is strictly frozen to the 3 legacy files below.
is_allowed_ringcore_import() {
    local module="$1" file_base="$2"
    case "$module" in
        Foundation|CoreGraphics|Combine|QuartzCore)
            return 0 ;;
        AppKit)
            case "$file_base" in
                QuickAppPickerModel.swift|RingLaunchLayerDriver.swift|StatusItemIcon.swift)
                    return 0 ;;
                *)
                    return 1 ;;
            esac ;;
        *)
            return 1 ;;
    esac
}

readme_marker_for_slot_action() {
    local action_case="$1"
    case "$action_case" in
        app)          printf '%s' '**应用**' ;;
        webURL)       printf '%s' '**网址**' ;;
        file)         printf '%s' '**文件' ;;
        systemAction) printf '%s' '**快捷功能**' ;;
        shortcut)     printf '%s' '**快捷指令**' ;;
        folder)       printf '%s' '**文件夹**' ;;
        *)            return 1 ;;
    esac
}

checked_files=0

# 1. Check RingCore import boundaries.
if [ -d "$SOURCES_DIR/RingCore" ]; then
    while IFS= read -r -d '' file; do
        base="$(basename "$file")"
        while IFS= read -r line; do
            mod="$(printf '%s' "$line" | sed -nE 's/^[[:space:]]*(@testable[[:space:]]+)?import[[:space:]]+([A-Za-z_][A-Za-z0-9_]*).*/\2/p')"
            [ -n "$mod" ] || continue
            if ! is_allowed_ringcore_import "$mod" "$base"; then
                violation "Sources/RingCore/${base} 不允许导入模块「${mod}」（RingCore 保持纯逻辑边界，禁止新增 AppKit/SwiftUI 依赖）"
            fi
        done < "$file"
    done < <(find "$SOURCES_DIR/RingCore" -type f -name '*.swift' -print0 | sort -z)
fi

# 2. Check single-file line-count ratchet across Sources/ and Tests/.
check_tree_sizes() {
    local dir="$1" prefix="$2"
    [ -d "$dir" ] || return 0
    while IFS= read -r -d '' file; do
        rel="${prefix}/${file#"$dir"/}"
        lines="$(wc -l < "$file" | tr -d '[:space:]')"
        limit="$(max_lines_for "$rel")"
        checked_files=$((checked_files + 1))
        if [ "$lines" -gt "$limit" ]; then
            violation "${rel} 共 ${lines} 行，超过上限 ${limit} 行（请拆分模块，不要继续往大文件堆砌）"
        fi
    done < <(find "$dir" -type f -name '*.swift' -print0 | sort -z)
}

check_tree_sizes "$SOURCES_DIR" "Sources"
check_tree_sizes "$TESTS_DIR" "Tests"

# 3. Keep warm ceramic ring palette single-sourced in RingMaterialTheme.swift.
if [ -d "$SOURCES_DIR/RingApp" ]; then
    while IFS= read -r -d '' file; do
        base="$(basename "$file")"
        [ "$base" = "RingMaterialTheme.swift" ] && continue
        if grep -Eq '0xF6[[:space:]]*/[[:space:]]*255|0xEE[[:space:]]*/[[:space:]]*255|0xE3[[:space:]]*/[[:space:]]*255' "$file"; then
            violation "Sources/RingApp/${base} 重复硬编码了圆环暖纸色板，请统一引用 RingMaterialTheme"
        fi
    done < <(find "$SOURCES_DIR/RingApp" -type f -name '*.swift' -print0 | sort -z)
fi

# 4. Keep SlotAction cases in Configuration.swift documented in README.md.
config_file="$SOURCES_DIR/RingCore/Configuration.swift"
if [ -f "$config_file" ]; then
    slot_cases="$(awk '
        /^[[:space:]]*public enum SlotAction([[:space:]:{]|$)/ { in_enum = 1; next }
        in_enum && /^[[:space:]]*(public|internal|private|fileprivate)[[:space:]]+(var|func|enum|init)/ { exit }
        in_enum && /^[[:space:]]*}/ { exit }
        in_enum && /^[[:space:]]*case[[:space:]]+[A-Za-z_][A-Za-z0-9_]*/ {
            line = $0
            sub(/^[[:space:]]*case[[:space:]]+/, "", line)
            sub(/[^A-Za-z0-9_].*$/, "", line)
            print line
        }
    ' "$config_file")"

    if [ -z "$slot_cases" ]; then
        violation "未能从 Sources/RingCore/Configuration.swift 解析出 SlotAction 枚举项"
    elif [ ! -f "$README_PATH" ]; then
        violation "缺少文档文件：${README_PATH}"
    else
        while IFS= read -r action_case; do
            [ -n "$action_case" ] || continue
            if ! marker="$(readme_marker_for_slot_action "$action_case")"; then
                violation "SlotAction 新增了未登记的槽位类型「${action_case}」，请同步更新 README.md 并在 check-code-hygiene.sh 登记"
                continue
            fi
            if ! grep -Fq -- "$marker" "$README_PATH"; then
                violation "README.md 缺少槽位类型「${action_case}」的功能说明（期望包含 ${marker}）"
            fi
        done <<< "$slot_cases"
    fi
fi

if [ "$violations" -gt 0 ]; then
    exit 2
fi

echo "OK code hygiene: ${checked_files} Swift files checked (imports, line-count ratchet, theme & README sync clean)"
