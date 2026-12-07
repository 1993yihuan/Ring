#!/bin/bash
# Enforces two architectural guardrails so codebase weeds cannot grow back:
#   1. RingCore framework boundary: only approved core frameworks are allowed, and
#      AppKit usage is frozen to the existing 3-file allowlist (never SwiftUI).
#   2. Single-file line-count ratchet: new/regular Swift files stay <= 800 lines,
#      and legacy large files have explicit ceilings that may only go down.
#
# Exits 2 on any violation.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCES_DIR="${RING_SOURCES_DIR:-$ROOT/Sources}"
TESTS_DIR="${RING_TESTS_DIR:-$ROOT/Tests}"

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
        Sources/RingApp/RingPreviewHostView.swift) echo 1060 ;;
        Sources/RingApp/AppCoordinator.swift)      echo 1100 ;;
        Sources/RingApp/QuickAppPickerView.swift)  echo 1140 ;;
        Tests/RingCoreTests/TriggerTests.swift)    echo 920 ;;
        Tests/RingCoreTests/RingCoreTests.swift)   echo 3260 ;;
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

if [ "$violations" -gt 0 ]; then
    exit 2
fi

echo "OK code hygiene: ${checked_files} Swift files checked (imports & line-count ratchet clean)"
