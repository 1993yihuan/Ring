#!/bin/bash
# Enforces architectural and hygiene guardrails so codebase weeds cannot grow back:
#   1. RingCore framework boundary: only approved core frameworks are allowed, and
#      AppKit usage is frozen to the existing 2-file allowlist (never SwiftUI).
#   2. Single-file line-count limit: all Swift files stay <= 800 lines.
#   3. Shared ring material theme: warm ceramic plate palette stays exclusively in
#      Sources/RingApp/RingMaterialTheme.swift instead of being duplicated across views.
#   4. SlotAction <-> README.md & website/index.html doc sync: every SlotAction case
#      in Configuration.swift must be mapped here and documented in both README and website.
#   5. StrictConcurrency lock-in: every target in Package.swift must keep StrictConcurrency
#      enabled, and Swift code must not re-introduce `nonisolated(unsafe)`.
#   6. Production QuickAppScanner boundary: RingApp must use `QuickAppScanner.live(...)`
#      instead of calling `QuickAppScanner(...)` directly outside QuickAppScanner+Live.swift.
#
# Exits 2 on any violation.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCES_DIR="${RING_SOURCES_DIR:-$ROOT/Sources}"
TESTS_DIR="${RING_TESTS_DIR:-$ROOT/Tests}"
README_PATH="${RING_README_PATH:-$ROOT/README.md}"
WEBSITE_INDEX_PATH="${RING_WEBSITE_INDEX_PATH:-$ROOT/website/index.html}"
PACKAGE_PATH="${RING_PACKAGE_PATH:-$ROOT/Package.swift}"

DEFAULT_MAX_LINES=800
violations=0

violation() {
    echo "代码卫生门禁失败：$1" >&2
    violations=$((violations + 1))
}

# All legacy large files have been split; enforce the 800-line ceiling uniformly.
max_lines_for() {
    echo "$DEFAULT_MAX_LINES"
}

# Approved frameworks for RingCore. AppKit is strictly frozen to the 2 legacy files below.
is_allowed_ringcore_import() {
    local module="$1" file_base="$2"
    case "$module" in
        Foundation|CoreGraphics|Combine|QuartzCore)
            return 0 ;;
        AppKit)
            case "$file_base" in
                RingLaunchLayerDriver.swift|StatusItemIcon.swift)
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

website_marker_for_slot_action() {
    local action_case="$1"
    case "$action_case" in
        app)          printf '%s' '应用' ;;
        webURL)       printf '%s' '网址' ;;
        file)         printf '%s' '文件' ;;
        systemAction) printf '%s' '系统动作' ;;
        shortcut)     printf '%s' '快捷指令' ;;
        folder)       printf '%s' '文件夹' ;;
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

# 4. Keep SlotAction cases in Configuration.swift documented in README.md and website/index.html.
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
    else
        if [ ! -f "$README_PATH" ]; then
            violation "缺少文档文件：${README_PATH}"
        fi
        if [ ! -f "$WEBSITE_INDEX_PATH" ]; then
            violation "缺少官网页面：${WEBSITE_INDEX_PATH}"
        elif grep -Fq -- '四类动作' "$WEBSITE_INDEX_PATH"; then
            violation "website/index.html 仍包含过时文案「四类动作」，请同步当前 SlotAction 能力"
        fi

        while IFS= read -r action_case; do
            [ -n "$action_case" ] || continue
            if ! marker="$(readme_marker_for_slot_action "$action_case")"; then
                violation "SlotAction 新增了未登记的槽位类型「${action_case}」，请同步更新 README.md、website/index.html 并在 check-code-hygiene.sh 登记"
                continue
            fi
            if [ -f "$README_PATH" ] && ! grep -Fq -- "$marker" "$README_PATH"; then
                violation "README.md 缺少槽位类型「${action_case}」的功能说明（期望包含 ${marker}）"
            fi
            if web_marker="$(website_marker_for_slot_action "$action_case")"; then
                if [ -f "$WEBSITE_INDEX_PATH" ] && ! grep -Fq -- "$web_marker" "$WEBSITE_INDEX_PATH"; then
                    violation "website/index.html 缺少槽位类型「${action_case}」的功能说明（期望包含 ${web_marker}）"
                fi
            else
                violation "SlotAction 类型「${action_case}」未在 check-code-hygiene.sh 登记官网关键词"
            fi
        done <<< "$slot_cases"
    fi
fi

# 5. Keep StrictConcurrency enabled for every target declared in Package.swift.
if [ -f "$PACKAGE_PATH" ]; then
    strict_check="$(awk '
        function count_char(str, ch,    i, n) {
            n = 0
            for (i = 1; i <= length(str); i++) {
                if (substr(str, i, 1) == ch) n++
            }
            return n
        }
        {
            line = $0
            sub(/\/\/.*$/, "", line)
            if (!in_target && line ~ /\.(target|executableTarget|testTarget)[[:space:]]*\(/) {
                in_target = 1
                depth = 0
                has_strict = 0
                target_name = "<unnamed>"
                total_targets++
            }
            if (in_target) {
                if (match(line, /name:[[:space:]]*"[^"]+"/)) {
                    seg = substr(line, RSTART, RLENGTH)
                    sub(/^name:[[:space:]]*"/, "", seg)
                    sub(/"$/, "", seg)
                    target_name = seg
                }
                if (line ~ /\.enableExperimentalFeature\("StrictConcurrency"\)/) {
                    has_strict = 1
                }
                depth += count_char(line, "(") - count_char(line, ")")
                if (depth <= 0) {
                    if (!has_strict) {
                        print "MISSING:" target_name
                    }
                    in_target = 0
                }
            }
        }
        END {
            if (total_targets == 0) {
                print "NO_TARGETS"
            }
        }
    ' "$PACKAGE_PATH")"

    while IFS= read -r entry; do
        [ -n "$entry" ] || continue
        if [ "$entry" = "NO_TARGETS" ]; then
            violation "未能从 Package.swift 解析出任何 target，请检查 StrictConcurrency 配置"
        elif [[ "$entry" == MISSING:* ]]; then
            missing_target="${entry#MISSING:}"
            violation "Package.swift 中 target「${missing_target}」未开启 .enableExperimentalFeature(\"StrictConcurrency\")"
        fi
    done <<< "$strict_check"
fi

# 6. Disallow `nonisolated(unsafe)` across Sources/ and Tests/.
check_no_nonisolated_unsafe() {
    local dir="$1" prefix="$2"
    [ -d "$dir" ] || return 0
    while IFS= read -r -d '' file; do
        rel="${prefix}/${file#"$dir"/}"
        if sed 's://.*$::' "$file" | grep -Eq 'nonisolated[[:space:]]*\([[:space:]]*unsafe[[:space:]]*\)'; then
            violation "${rel} 禁止使用 nonisolated(unsafe)（请改用明确的锁保护、@MainActor 或 Sendable 隔离）"
        fi
    done < <(find "$dir" -type f -name '*.swift' -print0 | sort -z)
}

check_no_nonisolated_unsafe "$SOURCES_DIR" "Sources"
check_no_nonisolated_unsafe "$TESTS_DIR" "Tests"

# 7. Keep RingApp production code on QuickAppScanner.live(...) instead of raw default init.
if [ -d "$SOURCES_DIR/RingApp" ]; then
    while IFS= read -r -d '' file; do
        base="$(basename "$file")"
        [ "$base" = "QuickAppScanner+Live.swift" ] && continue
        if sed 's://.*$::' "$file" | grep -Eq '(^|[^A-Za-z0-9_])QuickAppScanner[[:space:]]*\('; then
            violation "Sources/RingApp/${base} 禁止直接调用 QuickAppScanner(...)，请统一使用 QuickAppScanner.live(...) 以免运行中应用列表静默为空"
        fi
    done < <(find "$SOURCES_DIR/RingApp" -type f -name '*.swift' -print0 | sort -z)
fi

if [ "$violations" -gt 0 ]; then
    exit 2
fi

echo "OK code hygiene: ${checked_files} Swift files checked (imports, line-count, theme, docs/website sync, StrictConcurrency & scanner guards clean)"
