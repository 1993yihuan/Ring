#!/bin/bash
# Enforces architectural and hygiene guardrails so codebase weeds cannot grow back:
#   1. RingCore framework boundary: only approved core frameworks are allowed, and
#      AppKit usage is frozen to the existing 2-file allowlist (never SwiftUI).
#   2. Single-file line-count limit: all Swift files stay <= 800 lines.
#   3. Shared ring material theme & appearance boundary: light warm-ceramic and dark
#      charcoal-ceramic plate palettes stay exclusively in Sources/RingApp/RingMaterialTheme.swift,
#      NSAppearance(named:) stays exclusively in Sources/RingApp/AppearanceMode+AppKit.swift,
#      and segmented track borders stay in Sources/RingApp/SettingsTheme.swift (SettingsSegmentedControl).
#   4. SlotAction <-> README.md & website/index.html doc sync: every SlotAction case
#      in Configuration.swift must be mapped here and documented in both README and website.
#   5. StrictConcurrency lock-in: every target in Package.swift must keep StrictConcurrency
#      enabled, and Swift code must not re-introduce `nonisolated(unsafe)`.
#   6. Production QuickAppScanner boundary: RingApp must use `QuickAppScanner.live(...)`
#      instead of calling `QuickAppScanner(...)` directly outside QuickAppScanner+Live.swift.
#   7. Unified haptic tracking entry: RingApp must not call legacy `handlePointerUpdate(...)`
#      or bypass `AppCoordinator+SubArc.swift` to call `handleSubArcPointerUpdate(...)`.
#   8. Haptic copy & protocol doc parity: block stale wording (`触控板轻微震动反馈`), keep
#      SettingsRootView.swift title/Toggle/accessibilityLabel synced with README.md and mention
#      outer-arc items, and keep RingHapticFeedbackPerforming doc aligned with slot + outer-arc.
#   9. Project-scoped test scratch directory: Tests/ must use testScratchDirectory()
#      (RING_TEST_DATA_DIR / build/test-data) and never FileManager.default.temporaryDirectory
#      or NSTemporaryDirectory().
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

# 2. Check single-file line-count ratchet across Sources/ and Tests/.
check_tree_sizes() {
    local dir="$1" prefix="$2"
    [ -d "$dir" ] || return 0
    local files=()
    while IFS= read -r -d '' file; do
        files+=("$file")
    done < <(find "$dir" -type f -name '*.swift' -print0 | sort -z)
    local count="${#files[@]}"
    [ "$count" -gt 0 ] || return 0
    checked_files=$((checked_files + count))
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
        fi
    done < <(wc -l "${files[@]}")
}

check_tree_sizes "$SOURCES_DIR" "Sources"
check_tree_sizes "$TESTS_DIR" "Tests"

# 3, 7, 8. Single-pass RingApp checks: theme palette, QuickAppScanner.live, and unified haptic entry.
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

# 6. Disallow `nonisolated(unsafe)` across Sources/ and Tests/ (single awk pass per tree).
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

# 10. Disallow system temp directories in Tests/ (must stay in project build/test-data via testScratchDirectory()).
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

# 9. Keep haptic UI copy, README, and RingHapticFeedbackPerforming doc comment aligned.
if [ -f "$README_PATH" ] && grep -Fq -- '触控板轻微震动反馈' "$README_PATH"; then
    violation "README.md 仍包含过时文案「触控板轻微震动反馈」，请同步当前切档触感设置名称"
fi

if [ -d "$SOURCES_DIR/RingCore" ]; then
    ring_strings_files=()
    while IFS= read -r -d '' file; do
        ring_strings_files+=("$file")
    done < <(find "$SOURCES_DIR/RingCore" -maxdepth 1 -type f -name 'RingStrings+*.swift' -print0 | sort -z)
    if [ "${#ring_strings_files[@]}" -gt 0 ] && grep -Fq -- '触控板轻微震动反馈' "${ring_strings_files[@]}"; then
        violation "Sources/RingCore/RingStrings+*.swift 仍包含过时文案「触控板轻微震动反馈」，请同步当前切档触感文案"
    fi
fi

lookup_localized_pair() {
    local target_key="$1"
    shift
    [ "$#" -gt 0 ] || return 0
    awk -v key="$target_key" '
        function extract_field(buf, field,    pat, s, out, i, ch, esc) {
            pat = field "[[:space:]]*:[[:space:]]*\""
            if (!match(buf, pat)) return ""
            s = substr(buf, RSTART + RLENGTH)
            out = ""
            esc = 0
            for (i = 1; i <= length(s); i++) {
                ch = substr(s, i, 1)
                if (esc) {
                    out = out ch
                    esc = 0
                } else if (ch == "\\") {
                    esc = 1
                } else if (ch == "\"") {
                    break
                } else {
                    out = out ch
                }
            }
            return out
        }
        {
            if (in_case) {
                if ($0 ~ /^[[:space:]]*case[[:space:]]+/ || $0 ~ /^[[:space:]]*\}[[:space:]]*$/) {
                    zh = extract_field(block, "zh")
                    en = extract_field(block, "en")
                    print "ZH=" zh
                    print "EN=" en
                    exit
                }
                block = block "\n" $0
            } else if ($0 ~ ("^[[:space:]]*case[[:space:]]+\\." key "([[:space:]:]|$)")) {
                in_case = 1
                block = $0
            }
        }
        END {
            if (in_case) {
                zh = extract_field(block, "zh")
                en = extract_field(block, "en")
                print "ZH=" zh
                print "EN=" en
            }
        }
    ' "$@"
}

settings_view_file="$SOURCES_DIR/RingApp/SettingsRootView.swift"
if [ -f "$settings_view_file" ]; then
    if grep -Fq -- '触控板轻微震动反馈' "$settings_view_file"; then
        violation "Sources/RingApp/SettingsRootView.swift 仍包含过时文案「触控板轻微震动反馈」，请同步当前切档触感文案"
    fi

    haptic_ui_meta="$(awk '
        function extract_quoted(line, pattern,    seg) {
            if (match(line, pattern)) {
                seg = substr(line, RSTART, RLENGTH)
                sub(/^[^"]*"/, "", seg)
                sub(/"[^"]*$/, "", seg)
                return seg
            }
            return ""
        }
        function extract_loc_key(line, pattern,    seg) {
            if (match(line, pattern)) {
                seg = substr(line, RSTART, RLENGTH)
                sub(/^.*\./, "", seg)
                sub(/\).*$/, "", seg)
                return seg
            }
            return ""
        }
        {
            ring[NR % 24] = $0
            if (!seen_haptic && $0 ~ /model\.hapticFeedbackEnabled/) {
                seen_haptic = 1
                in_toggle = 1
                countdown = 12
                start = NR - 18
                if (start < 1) start = 1
                for (i = NR - 1; i >= start; i--) {
                    if (ring[i % 24] ~ /HStack[[:space:]]*\(|Rectangle[[:space:]]*\(/) {
                        start = i
                        break
                    }
                }
                for (i = start; i < NR; i++) {
                    prev = ring[i % 24]
                    k = extract_loc_key(prev, "Text\\(RingLocalization\\.text\\((RingSettingsStringKey)?\\.[A-Za-z0-9_]+\\)")
                    if (k != "") {
                        if (heading_key == "") {
                            heading_key = k
                        } else if (subtitle_key == "") {
                            subtitle_key = k
                        }
                    }
                    if (heading == "") {
                        q = extract_quoted(prev, "Text\\(\"[^\"]+\"")
                        if (q != "") heading = q
                    }
                    if (index(prev, "外弧") > 0) {
                        has_outer_arc = 1
                    }
                }
                next
            }
            if (in_toggle) {
                if (toggle_key == "") {
                    k = extract_loc_key($0, "Text\\(RingLocalization\\.text\\((RingSettingsStringKey)?\\.[A-Za-z0-9_]+\\)")
                    if (k != "") toggle_key = k
                }
                if (toggle_label == "") {
                    q = extract_quoted($0, "Text\\(\"[^\"]+\"")
                    if (q != "") toggle_label = q
                }
                if (a11y_key == "") {
                    k = extract_loc_key($0, "\\.accessibilityLabel\\(RingLocalization\\.text\\((RingSettingsStringKey)?\\.[A-Za-z0-9_]+\\)")
                    if (k != "") a11y_key = k
                }
                if (a11y_label == "") {
                    q = extract_quoted($0, "\\.accessibilityLabel\\(\"[^\"]+\"")
                    if (q != "") a11y_label = q
                }
                countdown--
                if (countdown <= 0) {
                    in_toggle = 0
                }
            }
        }
        END {
            if (seen_haptic) {
                print "HEADING=" heading
                print "TOGGLE=" toggle_label
                print "A11Y=" a11y_label
                print "OUTER_ARC=" (has_outer_arc ? 1 : 0)
                print "HEADING_KEY=" heading_key
                print "SUBTITLE_KEY=" subtitle_key
                print "TOGGLE_KEY=" toggle_key
                print "A11Y_KEY=" a11y_key
            }
        }
    ' "$settings_view_file")"

    if [ -n "$haptic_ui_meta" ]; then
        haptic_heading=""
        haptic_toggle=""
        haptic_a11y=""
        haptic_outer_arc="0"
        haptic_heading_key=""
        haptic_subtitle_key=""
        haptic_toggle_key=""
        haptic_a11y_key=""
        while IFS= read -r kv; do
            case "$kv" in
                HEADING=*)      haptic_heading="${kv#HEADING=}" ;;
                TOGGLE=*)       haptic_toggle="${kv#TOGGLE=}" ;;
                A11Y=*)         haptic_a11y="${kv#A11Y=}" ;;
                OUTER_ARC=*)    haptic_outer_arc="${kv#OUTER_ARC=}" ;;
                HEADING_KEY=*)  haptic_heading_key="${kv#HEADING_KEY=}" ;;
                SUBTITLE_KEY=*) haptic_subtitle_key="${kv#SUBTITLE_KEY=}" ;;
                TOGGLE_KEY=*)   haptic_toggle_key="${kv#TOGGLE_KEY=}" ;;
                A11Y_KEY=*)     haptic_a11y_key="${kv#A11Y_KEY=}" ;;
            esac
        done <<< "$haptic_ui_meta"

        if [ -n "$haptic_heading_key" ] || [ -n "$haptic_toggle_key" ] || [ -n "$haptic_a11y_key" ]; then
            if [ -z "$haptic_heading_key" ] || [ "$haptic_heading_key" != "$haptic_toggle_key" ] || [ "$haptic_heading_key" != "$haptic_a11y_key" ]; then
                violation "Sources/RingApp/SettingsRootView.swift 中触感设置的标题、Toggle 文案与 accessibilityLabel 本地化 key 不一致（heading=${haptic_heading_key}, toggle=${haptic_toggle_key}, a11y=${haptic_a11y_key}）"
            fi

            ring_strings_files=()
            if [ -d "$SOURCES_DIR/RingCore" ]; then
                while IFS= read -r -d '' file; do
                    ring_strings_files+=("$file")
                done < <(find "$SOURCES_DIR/RingCore" -maxdepth 1 -type f -name 'RingStrings+*.swift' -print0 | sort -z)
            fi

            resolved_heading_zh=""
            if [ -n "$haptic_heading_key" ] && [ "${#ring_strings_files[@]}" -gt 0 ]; then
                while IFS= read -r row; do
                    case "$row" in
                        ZH=*) resolved_heading_zh="${row#ZH=}" ;;
                    esac
                done < <(lookup_localized_pair "$haptic_heading_key" "${ring_strings_files[@]}")
            fi

            if [ -z "$resolved_heading_zh" ]; then
                violation "未能从 RingStrings+*.swift 解析触感标题 key「${haptic_heading_key}」的中文文案"
            elif [ -f "$README_PATH" ] && ! grep -Fq -- "「${resolved_heading_zh}」" "$README_PATH"; then
                violation "README.md 缺少与 SettingsRootView.swift 一致的触感设置项「${resolved_heading_zh}」"
            fi

            resolved_sub_zh=""
            resolved_sub_en=""
            if [ -n "$haptic_subtitle_key" ] && [ "${#ring_strings_files[@]}" -gt 0 ]; then
                while IFS= read -r row; do
                    case "$row" in
                        ZH=*) resolved_sub_zh="${row#ZH=}" ;;
                        EN=*) resolved_sub_en="${row#EN=}" ;;
                    esac
                done < <(lookup_localized_pair "$haptic_subtitle_key" "${ring_strings_files[@]}")
            fi

            if [ -z "$haptic_subtitle_key" ] || [[ "$resolved_sub_zh" != *外弧* ]]; then
                violation "Sources/RingApp/SettingsRootView.swift 中触感设置中文副标题缺少外弧文件夹子项说明（期望包含「外弧」，实际=${resolved_sub_zh}）"
            fi
            sub_en_lower="$(printf '%s' "$resolved_sub_en" | tr '[:upper:]' '[:lower:]')"
            if [[ "$sub_en_lower" != *outer-arc* ]] && [[ "$sub_en_lower" != *"outer arc"* ]]; then
                violation "Sources/RingApp/SettingsRootView.swift 中触感设置英文副标题缺少外弧说明（期望包含 outer-arc 或 outer arc，实际=${resolved_sub_en}）"
            fi
        else
            if [ -z "$haptic_heading" ] || [ "$haptic_heading" != "$haptic_toggle" ] || [ "$haptic_heading" != "$haptic_a11y" ]; then
                violation "Sources/RingApp/SettingsRootView.swift 中触感设置的标题、Toggle 文案与 accessibilityLabel 不一致（heading=${haptic_heading}, toggle=${haptic_toggle}, a11y=${haptic_a11y}）"
            fi
            if [ "$haptic_outer_arc" != "1" ]; then
                violation "Sources/RingApp/SettingsRootView.swift 中触感设置副标题缺少外弧文件夹子项说明（期望包含「外弧」）"
            fi
            if [ -n "$haptic_heading" ] && [ -f "$README_PATH" ] && ! grep -Fq -- "「${haptic_heading}」" "$README_PATH"; then
                violation "README.md 缺少与 SettingsRootView.swift 一致的触感设置项「${haptic_heading}」"
            fi
        fi
    fi
fi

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

echo "OK code hygiene: ${checked_files} Swift files checked (imports, line-count, theme/appearance/segmented, test-scratch, docs/website sync, StrictConcurrency, scanner & haptic guards clean)"
