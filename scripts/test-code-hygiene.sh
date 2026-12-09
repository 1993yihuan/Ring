#!/bin/bash
# Tests scripts/check-code-hygiene.sh against the live repo and synthetic violations
# inside build/tmp so no real project file is modified.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build/tmp/code-hygiene-test"
rm -rf "$WORK"
mkdir -p "$WORK"

checks=0
failures=0
check() {
    local name="$1" ok="$2" detail="${3:-}"
    checks=$((checks + 1))
    if [ "$ok" = "1" ]; then
        printf 'PASS %s%s\n' "$name" "${detail:+ — $detail}"
    else
        printf 'FAIL %s%s\n' "$name" "${detail:+ — $detail}"
        failures=$((failures + 1))
    fi
}

expect_refusal() {
    local name="$1" src_dir="$2" test_dir="$3"
    local readme_file="${4:-$ROOT/README.md}"
    local website_file="${5:-$ROOT/website/index.html}"
    local package_file="${6:-$ROOT/Package.swift}"
    local code stderr_text
    set +e
    RING_SOURCES_DIR="$src_dir" \
    RING_TESTS_DIR="$test_dir" \
    RING_README_PATH="$readme_file" \
    RING_WEBSITE_INDEX_PATH="$website_file" \
    RING_PACKAGE_PATH="$package_file" \
        "$ROOT/scripts/check-code-hygiene.sh" >/dev/null 2>"$WORK/stderr"
    code=$?
    set -e
    stderr_text="$(cat "$WORK/stderr")"
    if [ "$code" -eq 2 ] && [ -n "$stderr_text" ]; then
        check "${name}（exit=2）" 1 "$(printf '%s' "$stderr_text" | tail -1)"
    else
        check "${name}（exit=2）" 0 "退出码 ${code}，stderr=${stderr_text}"
    fi
}

# 1. 真实仓库当前全部通过。
if output="$("$ROOT/scripts/check-code-hygiene.sh" 2>&1)"; then
    check "仓库当前代码卫生门禁" 1 "$output"
else
    check "仓库当前代码卫生门禁" 0 "$output"
fi

# 2. RingCore 新增文件引入 AppKit -> 拒绝。
f1="$WORK/new-appkit"
mkdir -p "$f1/Sources/RingCore" "$f1/Tests/RingCoreTests"
printf 'import Foundation\nimport AppKit\n' > "$f1/Sources/RingCore/NewLogic.swift"
expect_refusal "RingCore 非白名单文件引入 AppKit" "$f1/Sources" "$f1/Tests"

# 3. RingCore 引入 SwiftUI -> 拒绝。
f2="$WORK/swiftui-in-core"
mkdir -p "$f2/Sources/RingCore" "$f2/Tests/RingCoreTests"
printf 'import SwiftUI\n' > "$f2/Sources/RingCore/StatusItemIcon.swift"
expect_refusal "RingCore 引入 SwiftUI" "$f2/Sources" "$f2/Tests"

# 4. 新建常规 Swift 文件超过 800 行 -> 拒绝。
f3="$WORK/oversized-new-file"
mkdir -p "$f3/Sources/RingApp" "$f3/Tests/RingCoreTests"
awk 'BEGIN { for (i=1; i<=805; i++) print "// line " i }' > "$f3/Sources/RingApp/BloatedView.swift"
expect_refusal "新建常规文件超过 800 行" "$f3/Sources" "$f3/Tests"

# 5. 已拆分的 RingCoreTests.swift 超过 800 行 -> 拒绝。
f4="$WORK/oversized-legacy-test"
mkdir -p "$f4/Sources/RingCore" "$f4/Tests/RingCoreTests"
awk 'BEGIN { for (i=1; i<=805; i++) print "// line " i }' > "$f4/Tests/RingCoreTests/RingCoreTests.swift"
expect_refusal "RingCoreTests.swift 超过 800 行" "$f4/Sources" "$f4/Tests"

# 6. 非 RingMaterialTheme.swift 文件重复硬编码暖纸色板 -> 拒绝。
f5="$WORK/duplicated-palette"
mkdir -p "$f5/Sources/RingApp" "$f5/Tests/RingCoreTests"
printf 'let top = NSColor(srgbRed: 0xF6 / 255, green: 0xF2 / 255, blue: 0xEC / 255, alpha: 1)\n' > "$f5/Sources/RingApp/DuplicatePlateView.swift"
expect_refusal "非主题文件重复硬编码暖纸色板" "$f5/Sources" "$f5/Tests"

# 7. README.md 漏写某个 SlotAction 类型说明 -> 拒绝。
f6="$WORK/stale-readme"
mkdir -p "$f6/Sources/RingCore" "$f6/Tests/RingCoreTests"
cat > "$f6/Sources/RingCore/Configuration.swift" <<'EOF'
public enum SlotAction: Codable, Sendable, Equatable {
    case app(String)
    case folder(String)
    public var displayName: String { "" }
}
EOF
printf '# Ring\n- **应用**\n' > "$f6/README.md"
expect_refusal "README.md 漏写 SlotAction 类型说明" "$f6/Sources" "$f6/Tests" "$f6/README.md"

# 8. SlotAction 新增未登记类型 -> 拒绝。
f7="$WORK/unmapped-slot-action"
mkdir -p "$f7/Sources/RingCore" "$f7/Tests/RingCoreTests"
cat > "$f7/Sources/RingCore/Configuration.swift" <<'EOF'
public enum SlotAction: Codable, Sendable, Equatable {
    case app(String)
    case workflowScript(String)
    public var displayName: String { "" }
}
EOF
printf '# Ring\n- **应用**\n' > "$f7/README.md"
expect_refusal "SlotAction 新增未登记槽位类型" "$f7/Sources" "$f7/Tests" "$f7/README.md"

# 9. QuickAppPickerModel.swift 已移出 AppKit 白名单，引入 AppKit -> 拒绝。
f8="$WORK/quick-app-picker-appkit"
mkdir -p "$f8/Sources/RingCore" "$f8/Tests/RingCoreTests"
printf 'import AppKit\nimport Foundation\n' > "$f8/Sources/RingCore/QuickAppPickerModel.swift"
expect_refusal "QuickAppPickerModel.swift 引入 AppKit" "$f8/Sources" "$f8/Tests"

# 10. website/index.html 漏写某个 SlotAction 类型说明 -> 拒绝。
f9="$WORK/stale-website-missing-action"
mkdir -p "$f9/Sources/RingCore" "$f9/Tests/RingCoreTests"
cat > "$f9/Sources/RingCore/Configuration.swift" <<'EOF'
public enum SlotAction: Codable, Sendable, Equatable {
    case app(String)
    case shortcut(String)
    public var displayName: String { "" }
}
EOF
printf '# Ring\n- **应用**\n- **快捷指令**\n' > "$f9/README.md"
printf '<html><body><h3>六类动作</h3><p>仅支持应用</p></body></html>\n' > "$f9/index.html"
expect_refusal "website/index.html 漏写 SlotAction 类型说明" "$f9/Sources" "$f9/Tests" "$f9/README.md" "$f9/index.html"

# 11. website/index.html 仍包含过时「四类动作」文案 -> 拒绝。
f10="$WORK/stale-website-four-actions"
mkdir -p "$f10/Sources/RingCore" "$f10/Tests/RingCoreTests"
cat > "$f10/Sources/RingCore/Configuration.swift" <<'EOF'
public enum SlotAction: Codable, Sendable, Equatable {
    case app(String)
    public var displayName: String { "" }
}
EOF
printf '# Ring\n- **应用**\n' > "$f10/README.md"
printf '<html><body><h3>四类动作</h3><p>应用</p></body></html>\n' > "$f10/index.html"
expect_refusal "website/index.html 包含过时四类动作文案" "$f10/Sources" "$f10/Tests" "$f10/README.md" "$f10/index.html"

# 12. Package.swift 中某 target 缺少 StrictConcurrency -> 拒绝。
f11="$WORK/missing-strict-concurrency"
mkdir -p "$f11/Sources/RingCore" "$f11/Tests/RingCoreTests"
cat > "$f11/Package.swift" <<'EOF'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "Ring",
    targets: [
        .target(
            name: "RingCore",
            swiftSettings: [
                .enableExperimentalFeature("StrictConcurrency")
            ]
        ),
        .executableTarget(name: "RingApp", dependencies: ["RingCore"])
    ]
)
EOF
expect_refusal "Package.swift target 缺少 StrictConcurrency" "$f11/Sources" "$f11/Tests" "$ROOT/README.md" "$ROOT/website/index.html" "$f11/Package.swift"

# 13. 源码引入 nonisolated(unsafe) -> 拒绝。
f12="$WORK/nonisolated-unsafe"
mkdir -p "$f12/Sources/RingApp" "$f12/Tests/RingCoreTests"
printf 'nonisolated(unsafe) var globalFlag = false\n' > "$f12/Sources/RingApp/UnsafeGlobal.swift"
expect_refusal "源码引入 nonisolated(unsafe)" "$f12/Sources" "$f12/Tests"

# 14. Sources/RingApp 非 QuickAppScanner+Live.swift 直接调用 QuickAppScanner(...) -> 拒绝。
f13="$WORK/raw-quick-app-scanner"
mkdir -p "$f13/Sources/RingApp" "$f13/Tests/RingCoreTests"
printf 'let scanner = QuickAppScanner()\n' > "$f13/Sources/RingApp/BadPicker.swift"
expect_refusal "RingApp 直接调用 QuickAppScanner 构造器" "$f13/Sources" "$f13/Tests"

rm -rf "$WORK"

if [ "$failures" -eq 0 ]; then
    echo "== $checks 项代码卫生门禁检查全部通过"
else
    echo "== 失败 $failures 项（共 $checks 项检查）"
    exit 1
fi
