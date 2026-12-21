#!/bin/bash
# Enforces architectural and hygiene guardrails so codebase weeds cannot grow back:
#   1. RingCore framework boundary: only approved core frameworks are allowed, and
#      AppKit usage is frozen to the existing 2-file allowlist (never SwiftUI).
#   2. Single-file line-count limit: all Swift files under Sources/ and Tests/, plus
#      shell/Python/Swift automation scripts under scripts/, stay <= 800 lines
#      (and emit a non-fatal warning when > 750 lines).
#   3. Shared ring material theme, appearance, settings controls & cache-pruner boundaries:
#      light warm-ceramic and dark charcoal-ceramic plate palettes stay in RingMaterialTheme.swift,
#      NSAppearance(named:) stays in AppearanceMode+AppKit.swift,
#      segmented track borders stay in SettingsTheme.swift (SettingsSegmentedControl),
#      and orphanedFileNames(...) stays in OrphanedPNGCachePruner.swift.
#   4. SlotAction <-> README.md, README.en.md, website/index.html & website/app.js sync:
#      delegates website i18n checks to scripts/lib/hygiene-website-i18n.py.
#   5. StrictConcurrency lock-in: every target in Package.swift keeps StrictConcurrency
#      enabled, and Swift code never re-introduces `nonisolated(unsafe)`.
#   6. Production QuickAppScanner boundary: RingApp uses `QuickAppScanner.live(...)`
#      outside QuickAppScanner+Live.swift.
#   7. Unified haptic tracking entry: RingApp never calls legacy `handlePointerUpdate(...)`
#      or bypasses `AppCoordinator+SubArc.swift` for `handleSubArcPointerUpdate(...)`.
#   8. General Settings & Haptic copy parity: delegates to scripts/lib/hygiene-general-settings.py
#      (blocks stale wording, enforces SettingsToggleRow reuse in GeneralSettingsPage, syncs every
#      general*Title in GeneralSettingsPage with README.md & README.en.md, and keeps haptic docs
#      aligned with slot + outer-arc).
#   9. Project-scoped temp & scratch directories: Tests/ uses testScratchDirectory() instead of
#      FileManager.default.temporaryDirectory / NSTemporaryDirectory(); scripts/*.sh never points
#      mktemp at /tmp.
#
# Exits 2 on any violation.
set -euo pipefail

SCRIPT_SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$SCRIPT_SELF_DIR/lib"
ROOT="$(cd "$SCRIPT_SELF_DIR/.." && pwd)"
SOURCES_DIR="${RING_SOURCES_DIR:-$ROOT/Sources}"
TESTS_DIR="${RING_TESTS_DIR:-$ROOT/Tests}"
README_PATH="${RING_README_PATH:-$ROOT/README.md}"
README_EN_PATH="${RING_README_EN_PATH:-$ROOT/README.en.md}"
WEBSITE_INDEX_PATH="${RING_WEBSITE_INDEX_PATH:-$ROOT/website/index.html}"
WEBSITE_APP_JS_PATH="${RING_WEBSITE_APP_JS_PATH:-$ROOT/website/app.js}"
PACKAGE_PATH="${RING_PACKAGE_PATH:-$ROOT/Package.swift}"
SCRIPTS_DIR="${RING_SCRIPTS_DIR:-$ROOT/scripts}"

DEFAULT_MAX_LINES=800
WARN_MAX_LINES=750
violations=0
warnings=0

violation() {
    echo "代码卫生门禁失败：$1" >&2
    violations=$((violations + 1))
}

warning() {
    echo "代码卫生预警：$1" >&2
    warnings=$((warnings + 1))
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

readme_en_marker_for_slot_action() {
    local action_case="$1"
    case "$action_case" in
        app)          printf '%s' '**Apps**' ;;
        webURL)       printf '%s' '**Web URLs**' ;;
        file)         printf '%s' '**Files & Folders**' ;;
        systemAction) printf '%s' '**System Actions**' ;;
        shortcut)     printf '%s' '**Shortcuts**' ;;
        folder)       printf '%s' '**Folders' ;;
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
checked_scripts=0

# 1. Check RingCore import boundaries (single awk pass over RingCore/*.swift; avoid per-line forks).
if [ -d "$SOURCES_DIR/RingCore" ]; then
    ringcore_files=()
    while IFS= read -r -d '' file; do
        ringcore_files+=("$file")
    done < <(find "$SOURCES_DIR/RingCore" -type f -name '*.swift' -print0 | sort -z)
    if [ "${#ringcore_files[@]}" -gt 0 ]; then
        while IFS=$'\t' read -r file mod; do
            [ -n "$mod" ] || continue
            base="$(basename "$file")"
            if ! is_allowed_ringcore_import "$mod" "$base"; then
                violation "Sources/RingCore/${base} 不允许导入模块「${mod}」（RingCore 保持纯逻辑边界，禁止新增 AppKit/SwiftUI 依赖）"
            fi
        done < <(awk '
            /^[[:space:]]*(@testable[[:space:]]+)?import[[:space:]]+[A-Za-z_][A-Za-z0-9_]*/ {
                line = $0
                sub(/^[[:space:]]*(@testable[[:space:]]+)?import[[:space:]]+/, "", line)
                sub(/[^A-Za-z0-9_].*$/, "", line)
                if (line != "") print FILENAME "\t" line
            }
        ' "${ringcore_files[@]}")
    fi
fi

# 2. Check single-file line-count ratchet across Sources/, Tests/, and scripts/.
check_tree_sizes() {
    local dir="$1" prefix="$2" counter_kind="$3"
    shift 3
    [ -d "$dir" ] || return 0
    local files=()
    while IFS= read -r -d '' file; do
        files+=("$file")
    done < <(find "$dir" -type f \( "$@" \) -print0 | sort -z)
    local count="${#files[@]}"
    [ "$count" -gt 0 ] || return 0
    if [ "$counter_kind" = "swift" ]; then
        checked_files=$((checked_files + count))
    else
        checked_scripts=$((checked_scripts + count))
    fi
    local idx=0
    while IFS= read -r row; do
        idx=$((idx + 1))
        if [ "$count" -gt 1 ] && [ "$idx" -gt "$count" ]; then
            break
        fi
        local trimmed="${row#"${row%%[![:space:]]*}"}"
        local lines="${trimmed%%[[:space:]]*}"
        local file="${files[$((idx - 1))]}"
        local rel="${prefix}/${file#"$dir"/}"
        if [ "$lines" -gt "$DEFAULT_MAX_LINES" ]; then
            violation "${rel} 共 ${lines} 行，超过上限 ${DEFAULT_MAX_LINES} 行（请拆分模块，不要继续往大文件堆砌）"
        elif [ "$lines" -gt "$WARN_MAX_LINES" ]; then
            warning "${rel} 共 ${lines} 行，接近上限 ${DEFAULT_MAX_LINES} 行（预警阈值 ${WARN_MAX_LINES} 行，建议尽快拆分）"
        fi
    done < <(wc -l "${files[@]}")
}

check_tree_sizes "$SOURCES_DIR" "Sources" "swift" -name '*.swift'
check_tree_sizes "$TESTS_DIR" "Tests" "swift" -name '*.swift'
check_tree_sizes "$SCRIPTS_DIR" "scripts" "script" -name '*.sh' -o -name '*.py' -o -name '*.swift'

# 3, 6, 7. Single-pass RingApp checks: theme palette, appearance, segmented control, pruner, scanner, haptic entry.
if [ -d "$SOURCES_DIR/RingApp" ]; then
    ringapp_files=()
    while IFS= read -r -d '' file; do
        ringapp_files+=("$file")
    done < <(find "$SOURCES_DIR/RingApp" -type f -name '*.swift' -print0 | sort -z)
    if [ "${#ringapp_files[@]}" -gt 0 ]; then
        while IFS=$'\t' read -r kind file; do
            [ -n "$kind" ] || continue
            base="$(basename "$file")"
            case "$kind" in
                PALETTE)
                    violation "Sources/RingApp/${base} 重复硬编码了圆环浅/深色陶瓷色板，请统一引用 RingMaterialTheme" ;;
                APPEARANCE_OVERRIDE)
                    violation "Sources/RingApp/${base} 禁止直接调用 NSAppearance(named:...)，请统一通过 AppearanceMode+AppKit.swift 映射外观模式" ;;
                SEGMENTED_TRACK)
                    violation "Sources/RingApp/${base} 禁止手工复制设置页分段胶囊轨道（controlTrackBorder），请统一复用 SettingsSegmentedControl" ;;
                ORPHAN_PRUNE)
                    violation "Sources/RingApp/${base} 禁止直接调用 orphanedFileNames(...) 重复实现缓存清理，请统一复用 OrphanedPNGCachePruner.prune(...)" ;;
                SCANNER)
                    violation "Sources/RingApp/${base} 禁止直接调用 QuickAppScanner(...)，请统一使用 QuickAppScanner.live(...) 以免运行中应用列表静默为空" ;;
                LEGACY_HAPTIC)
                    violation "Sources/RingApp/${base} 禁止调用旧主环触感入口 handlePointerUpdate(...)，请统一收口到 AppCoordinator+SubArc.swift 的 handleSubArcPointerUpdate(...)" ;;
                BYPASS_HAPTIC)
                    violation "Sources/RingApp/${base} 禁止绕过 AppCoordinator+SubArc.swift 直接调用 handleSubArcPointerUpdate(...)，初始化同步请调用 syncSubArcInitialPointer" ;;
            esac
        done < <(awk '
            function basename(path,    s) {
                s = path
                sub(/^.*\//, "", s)
                return s
            }
            {
                base = basename(FILENAME)
                code = $0
                sub(/\/\/.*$/, "", code)
                if (base != "RingMaterialTheme.swift" && !seen_palette[FILENAME] &&
                    (code ~ /0xF6[[:space:]]*\/[[:space:]]*255|0xEE[[:space:]]*\/[[:space:]]*255|0xE3[[:space:]]*\/[[:space:]]*255/ ||
                     code ~ /0x2F[[:space:]]*\/[[:space:]]*255.*0x2E[[:space:]]*\/[[:space:]]*255|0x26[[:space:]]*\/[[:space:]]*255.*0x25[[:space:]]*\/[[:space:]]*255|0x1F[[:space:]]*\/[[:space:]]*255.*0x1E[[:space:]]*\/[[:space:]]*255/)) {
                    seen_palette[FILENAME] = 1
                    print "PALETTE\t" FILENAME
                }
                if (base != "AppearanceMode+AppKit.swift" && !seen_appearance[FILENAME] &&
                    code ~ /(^|[^A-Za-z0-9_])NSAppearance[[:space:]]*\([[:space:]]*named[[:space:]]*:/) {
                    seen_appearance[FILENAME] = 1
                    print "APPEARANCE_OVERRIDE\t" FILENAME
                }
                if (base != "SettingsTheme.swift" && !seen_segmented[FILENAME] &&
                    code ~ /(^|[^A-Za-z0-9_])controlTrackBorder([^A-Za-z0-9_]|$)/) {
                    seen_segmented[FILENAME] = 1
                    print "SEGMENTED_TRACK\t" FILENAME
                }
                if (base != "OrphanedPNGCachePruner.swift" && !seen_orphan_prune[FILENAME] &&
                    code ~ /(^|[^A-Za-z0-9_])orphanedFileNames[[:space:]]*\(/) {
                    seen_orphan_prune[FILENAME] = 1
                    print "ORPHAN_PRUNE\t" FILENAME
                }
                if (base != "QuickAppScanner+Live.swift" && !seen_scanner[FILENAME] &&
                    code ~ /(^|[^A-Za-z0-9_])QuickAppScanner[[:space:]]*\(/) {
                    seen_scanner[FILENAME] = 1
                    print "SCANNER\t" FILENAME
                }
                if (!seen_legacy_haptic[FILENAME] &&
                    code ~ /(^|[^A-Za-z0-9_])handlePointerUpdate[[:space:]]*\(/) {
                    seen_legacy_haptic[FILENAME] = 1
                    print "LEGACY_HAPTIC\t" FILENAME
                }
                if (base != "AppCoordinator+SubArc.swift" && !seen_bypass_haptic[FILENAME] &&
                    code ~ /(^|[^A-Za-z0-9_])handleSubArcPointerUpdate[[:space:]]*\(/) {
                    seen_bypass_haptic[FILENAME] = 1
                    print "BYPASS_HAPTIC\t" FILENAME
                }
            }
        ' "${ringapp_files[@]}")
    fi
fi

# 4. Keep SlotAction cases in Configuration.swift documented in README.md, README.en.md, and website/index.html.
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
        [ -f "$README_PATH" ] || violation "缺少文档文件：${README_PATH}"
        [ -f "$README_EN_PATH" ] || violation "缺少英文文档文件：${README_EN_PATH}"
        if [ ! -f "$WEBSITE_INDEX_PATH" ]; then
            violation "缺少官网页面：${WEBSITE_INDEX_PATH}"
        elif grep -Fq -- '四类动作' "$WEBSITE_INDEX_PATH"; then
            violation "website/index.html 仍包含过时文案「四类动作」，请同步当前 SlotAction 能力"
        fi

        while IFS= read -r action_case; do
            [ -n "$action_case" ] || continue
            if ! marker="$(readme_marker_for_slot_action "$action_case")"; then
                violation "SlotAction 新增了未登记的槽位类型「${action_case}」，请同步更新 README.md、README.en.md、website/index.html 并在 check-code-hygiene.sh 登记"
                continue
            fi
            if [ -f "$README_PATH" ] && ! grep -Fq -- "$marker" "$README_PATH"; then
                violation "README.md 缺少槽位类型「${action_case}」的功能说明（期望包含 ${marker}）"
            fi
            if en_marker="$(readme_en_marker_for_slot_action "$action_case")"; then
                if [ -f "$README_EN_PATH" ] && ! grep -Fq -- "$en_marker" "$README_EN_PATH"; then
                    violation "README.en.md 缺少槽位类型「${action_case}」的英文功能说明（期望包含 ${en_marker}）"
                fi
            else
                violation "SlotAction 类型「${action_case}」未在 check-code-hygiene.sh 登记英文 README 关键词"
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

# 4b. Website i18n parity (delegated to scripts/lib/hygiene-website-i18n.py).
if [ -f "$WEBSITE_INDEX_PATH" ] && [ -f "$WEBSITE_APP_JS_PATH" ]; then
    i18n_issues="$(python3 "$LIB_DIR/hygiene-website-i18n.py" "$WEBSITE_INDEX_PATH" "$WEBSITE_APP_JS_PATH")"
    while IFS= read -r issue; do
        [ -n "$issue" ] || continue
        violation "$issue"
    done <<< "$i18n_issues"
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
                    if (!has_strict) print "MISSING:" target_name
                    in_target = 0
                }
            }
        }
        END {
            if (total_targets == 0) print "NO_TARGETS"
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

# 5b. Disallow `nonisolated(unsafe)` across Sources/ and Tests/.
check_no_nonisolated_unsafe() {
    local dir="$1" prefix="$2"
    [ -d "$dir" ] || return 0
    local files=()
    while IFS= read -r -d '' file; do
        files+=("$file")
    done < <(find "$dir" -type f -name '*.swift' -print0 | sort -z)
    [ "${#files[@]}" -gt 0 ] || return 0
    while IFS= read -r file; do
        [ -n "$file" ] || continue
        local rel="${prefix}/${file#"$dir"/}"
        violation "${rel} 禁止使用 nonisolated(unsafe)（请改用明确的锁保护、@MainActor 或 Sendable 隔离）"
    done < <(awk '
        {
            code = $0
            sub(/\/\/.*$/, "", code)
            if (!seen[FILENAME] && code ~ /nonisolated[[:space:]]*\([[:space:]]*unsafe[[:space:]]*\)/) {
                seen[FILENAME] = 1
                print FILENAME
            }
        }
    ' "${files[@]}")
}

check_no_nonisolated_unsafe "$SOURCES_DIR" "Sources"
check_no_nonisolated_unsafe "$TESTS_DIR" "Tests"

# 9. Disallow system temp directories in Tests/ and mktemp -> /tmp in scripts/*.sh.
if [ -d "$TESTS_DIR" ]; then
    test_swift_files=()
    while IFS= read -r -d '' file; do
        test_swift_files+=("$file")
    done < <(find "$TESTS_DIR" -type f -name '*.swift' -print0 | sort -z)
    if [ "${#test_swift_files[@]}" -gt 0 ]; then
        while IFS= read -r file; do
            [ -n "$file" ] || continue
            rel="Tests/${file#"$TESTS_DIR"/}"
            violation "${rel} 禁止直接使用系统临时目录（FileManager.default.temporaryDirectory / NSTemporaryDirectory），请统一调用 testScratchDirectory()"
        done < <(awk '
            {
                code = $0
                sub(/\/\/.*$/, "", code)
                if (!seen[FILENAME] &&
                    (code ~ /FileManager[[:space:]]*\.[[:space:]]*default[[:space:]]*\.[[:space:]]*temporaryDirectory/ ||
                     code ~ /(^|[^A-Za-z0-9_])NSTemporaryDirectory[[:space:]]*\(/)) {
                    seen[FILENAME] = 1
                    print FILENAME
                }
            }
        ' "${test_swift_files[@]}")
    fi
fi

if [ -d "$SCRIPTS_DIR" ]; then
    script_sh_files=()
    while IFS= read -r -d '' file; do
        script_sh_files+=("$file")
    done < <(find "$SCRIPTS_DIR" -maxdepth 1 -type f -name '*.sh' -print0 | sort -z)
    if [ "${#script_sh_files[@]}" -gt 0 ]; then
        while IFS= read -r file; do
            [ -n "$file" ] || continue
            base="$(basename "$file")"
            violation "scripts/${base} 禁止将 mktemp 指向或回退至系统 /tmp，请统一收口到 \$ROOT/build/tmp"
        done < <(awk '
            function basename(path,    s) {
                s = path
                sub(/^.*\//, "", s)
                return s
            }
            {
                base = basename(FILENAME)
                if (base == "check-code-hygiene.sh" || base == "test-code-hygiene.sh") next
                line = $0
                sub(/^[[:space:]]*#.*$/, "", line)
                if (!seen[FILENAME] && line ~ /(^|[^A-Za-z0-9_])mktemp[[:space:]]/ && line ~ /\/tmp/) {
                    seen[FILENAME] = 1
                    print FILENAME
                }
            }
        ' "${script_sh_files[@]}")
    fi
fi

# 8. General Settings parity, SettingsToggleRow reuse, and haptic copy checks.
general_issues="$(python3 "$LIB_DIR/hygiene-general-settings.py" "$SOURCES_DIR" "$README_PATH" "$README_EN_PATH")"
while IFS= read -r issue; do
    [ -n "$issue" ] || continue
    violation "$issue"
done <<< "$general_issues"

# 8b. Keep RingHapticFeedbackPerforming doc comment aligned with slot + outer-arc.
haptic_protocol_file="$SOURCES_DIR/RingCore/RingHapticFeedback.swift"
if [ -f "$haptic_protocol_file" ]; then
    proto_doc="$(awk '
        /^[[:space:]]*\/\/\// { doc = doc "\n" $0; next }
        /^[[:space:]]*public protocol RingHapticFeedbackPerforming([[:space:]:{]|$)/ {
            print "FOUND"
            print doc
            exit
        }
        { doc = "" }
    ' "$haptic_protocol_file")"
    if [ -n "$proto_doc" ]; then
        if ! printf '%s\n' "$proto_doc" | grep -Fq 'outer-arc' || ! printf '%s\n' "$proto_doc" | grep -Fq 'slot'; then
            violation "Sources/RingCore/RingHapticFeedback.swift 中 RingHapticFeedbackPerforming 协议注释需同时说明主环槽位（slot）与外弧子项（outer-arc）"
        fi
    fi
fi

if [ "$violations" -gt 0 ]; then
    exit 2
fi

warning_suffix=""
if [ "$warnings" -gt 0 ]; then
    warning_suffix=" (${warnings} line-count warnings > ${WARN_MAX_LINES})"
fi

echo "OK code hygiene: ${checked_files} Swift files + ${checked_scripts} scripts checked (imports, line-count, theme/appearance/settings/pruner, test-scratch/script-tmp, docs/i18n/website sync, StrictConcurrency, scanner & haptic guards clean)${warning_suffix}"
