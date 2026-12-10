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

expect_pass() {
    local name="$1" src_dir="$2" test_dir="$3"
    local readme_file="${4:-$ROOT/README.md}"
    local website_file="${5:-$ROOT/website/index.html}"
    local package_file="${6:-$ROOT/Package.swift}"
    local output code
    set +e
    output="$(RING_SOURCES_DIR="$src_dir" \
        RING_TESTS_DIR="$test_dir" \
        RING_README_PATH="$readme_file" \
        RING_WEBSITE_INDEX_PATH="$website_file" \
        RING_PACKAGE_PATH="$package_file" \
        "$ROOT/scripts/check-code-hygiene.sh" 2>&1)"
    code=$?
    set -e
    if [ "$code" -eq 0 ]; then
        check "${name}（exit=0）" 1 "$output"
    else
        check "${name}（exit=0）" 0 "退出码 ${code}，output=${output}"
    fi
}

# 1. 真实仓库当前全部通过，且耗时受性能预算门禁约束（防逐行子进程退化）。
start_sec="$SECONDS"
if output="$("$ROOT/scripts/check-code-hygiene.sh" 2>&1)"; then
    elapsed_sec=$((SECONDS - start_sec))
    check "仓库当前代码卫生门禁" 1 "${output}（耗时 ${elapsed_sec}s）"
    if [ "$elapsed_sec" -le 5 ]; then
        check "代码卫生门禁耗时预算（<= 5s）" 1 "${elapsed_sec}s"
    else
        check "代码卫生门禁耗时预算（<= 5s）" 0 "耗时 ${elapsed_sec}s 超过 5s 上限"
    fi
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

# 15. RingCore 白名单模块与注释（正向用例）-> 通过。
f14="$WORK/valid-ringcore-imports"
mkdir -p "$f14/Sources/RingCore" "$f14/Tests/RingCoreTests"
cat > "$f14/Sources/RingCore/PureLogic.swift" <<'EOF'
import Foundation
import CoreGraphics
import Combine
import QuartzCore
// import SwiftUI
EOF
printf 'import AppKit\nimport Foundation\n' > "$f14/Sources/RingCore/StatusItemIcon.swift"
printf 'import AppKit\nimport QuartzCore\n' > "$f14/Sources/RingCore/RingLaunchLayerDriver.swift"
expect_pass "RingCore 合法导入与白名单文件" "$f14/Sources" "$f14/Tests"

# 16. RingCore 使用 @testable import AppKit（非白名单文件）-> 拒绝。
f15="$WORK/testable-appkit-in-core"
mkdir -p "$f15/Sources/RingCore" "$f15/Tests/RingCoreTests"
printf '@testable import AppKit\n' > "$f15/Sources/RingCore/TestableBad.swift"
expect_refusal "RingCore 非白名单文件 @testable import AppKit" "$f15/Sources" "$f15/Tests"

# 17. RingApp 统一触感入口与文案/协议注释对齐（正向用例）-> 通过。
f16="$WORK/valid-haptic-and-copy"
mkdir -p "$f16/Sources/RingApp" "$f16/Sources/RingCore" "$f16/Tests/RingCoreTests"
cat > "$f16/Sources/RingApp/AppCoordinator+SubArc.swift" <<'EOF'
func sync() {
    _ = hapticTracker.handleSubArcPointerUpdate(target: nil, slots: [], isRingVisible: true, isEnabled: false)
}
EOF
cat > "$f16/Sources/RingApp/SettingsRootView.swift" <<'EOF'
HStack(alignment: .center) {
    VStack(alignment: .leading, spacing: 3) {
        Text("触控板切档触感反馈")
        Text("指针划过不同主环槽位或外弧文件夹子项时触发 Force Touch 切档触感反馈")
    }
    Toggle(isOn: Binding(get: { model.hapticFeedbackEnabled }, set: { _ in })) {
        Text("触控板切档触感反馈")
    }
    .accessibilityLabel("触控板切档触感反馈")
}
EOF
cat > "$f16/Sources/RingCore/RingHapticFeedback.swift" <<'EOF'
import Foundation
/// Performs level-change tactile selection feedback when entering a configured slot or outer-arc child item.
public protocol RingHapticFeedbackPerforming {
    func performSelectionFeedback()
}
EOF
printf '# Ring\n- 通用设置：「触控板切档触感反馈」\n' > "$f16/README.md"
expect_pass "RingApp 触感单一入口与文案/协议注释对齐" "$f16/Sources" "$f16/Tests" "$f16/README.md"

# 18. RingApp 再次调用旧主环入口 handlePointerUpdate(...) -> 拒绝。
f17="$WORK/ringapp-legacy-haptic"
mkdir -p "$f17/Sources/RingApp" "$f17/Tests/RingCoreTests"
printf '_ = hapticTracker.handlePointerUpdate(decision: nil, slots: [], isRingVisible: true, isEnabled: false)\n' > "$f17/Sources/RingApp/AppCoordinator+Presentation.swift"
expect_refusal "RingApp 调用旧入口 handlePointerUpdate" "$f17/Sources" "$f17/Tests"

# 19. RingApp 在 AppCoordinator+SubArc.swift 之外直接调用 handleSubArcPointerUpdate(...) -> 拒绝。
f18="$WORK/ringapp-bypass-haptic"
mkdir -p "$f18/Sources/RingApp" "$f18/Tests/RingCoreTests"
printf '_ = hapticTracker.handleSubArcPointerUpdate(target: nil, slots: [], isRingVisible: true, isEnabled: false)\n' > "$f18/Sources/RingApp/AppCoordinator+Presentation.swift"
expect_refusal "RingApp 绕过 SubArc 直接调用 handleSubArcPointerUpdate" "$f18/Sources" "$f18/Tests"

# 20. README.md 出现过时文案「触控板轻微震动反馈」-> 拒绝。
f19="$WORK/stale-readme-haptic-copy"
mkdir -p "$f19/Sources/RingCore" "$f19/Tests/RingCoreTests"
printf '# Ring\n- 「触控板轻微震动反馈」\n' > "$f19/README.md"
expect_refusal "README.md 包含过时触感文案" "$f19/Sources" "$f19/Tests" "$f19/README.md"

# 20b. SettingsRootView.swift 出现过时文案「触控板轻微震动反馈」-> 拒绝。
f19b="$WORK/stale-settings-haptic-copy"
mkdir -p "$f19b/Sources/RingApp" "$f19b/Tests/RingCoreTests"
printf 'Text("触控板轻微震动反馈")\n' > "$f19b/Sources/RingApp/SettingsRootView.swift"
expect_refusal "SettingsRootView.swift 包含过时触感文案" "$f19b/Sources" "$f19b/Tests"

# 21. SettingsRootView.swift 触感标题、Toggle 与 accessibilityLabel 不一致 -> 拒绝。
f20="$WORK/mismatched-settings-haptic-label"
mkdir -p "$f20/Sources/RingApp" "$f20/Tests/RingCoreTests"
cat > "$f20/Sources/RingApp/SettingsRootView.swift" <<'EOF'
HStack(alignment: .center) {
    VStack(alignment: .leading, spacing: 3) {
        Text("触控板切档触感反馈")
        Text("指针划过主环槽位或外弧文件夹子项")
    }
    Toggle(isOn: Binding(get: { model.hapticFeedbackEnabled }, set: { _ in })) {
        Text("触控板切档触感反馈")
    }
    .accessibilityLabel("旧无障碍标签")
}
EOF
printf '# Ring\n- 「触控板切档触感反馈」\n' > "$f20/README.md"
expect_refusal "SettingsRootView.swift 触感标签与 accessibilityLabel 不一致" "$f20/Sources" "$f20/Tests" "$f20/README.md"

# 22. SettingsRootView.swift 触感副标题漏提「外弧」-> 拒绝。
f21="$WORK/missing-outer-arc-subtitle"
mkdir -p "$f21/Sources/RingApp" "$f21/Tests/RingCoreTests"
cat > "$f21/Sources/RingApp/SettingsRootView.swift" <<'EOF'
HStack(alignment: .center) {
    VStack(alignment: .leading, spacing: 3) {
        Text("触控板切档触感反馈")
        Text("指针划过不同环形槽位时触发 Force Touch 触感反馈")
    }
    Toggle(isOn: Binding(get: { model.hapticFeedbackEnabled }, set: { _ in })) {
        Text("触控板切档触感反馈")
    }
    .accessibilityLabel("触控板切档触感反馈")
}
EOF
printf '# Ring\n- 「触控板切档触感反馈」\n' > "$f21/README.md"
expect_refusal "SettingsRootView.swift 触感副标题缺少外弧说明" "$f21/Sources" "$f21/Tests" "$f21/README.md"

# 23. README.md 未同步 SettingsRootView.swift 的触感设置标题 -> 拒绝。
f22="$WORK/readme-missing-haptic-title"
mkdir -p "$f22/Sources/RingApp" "$f22/Tests/RingCoreTests"
cat > "$f22/Sources/RingApp/SettingsRootView.swift" <<'EOF'
HStack(alignment: .center) {
    VStack(alignment: .leading, spacing: 3) {
        Text("触控板切档触感反馈")
        Text("指针划过主环槽位或外弧文件夹子项")
    }
    Toggle(isOn: Binding(get: { model.hapticFeedbackEnabled }, set: { _ in })) {
        Text("触控板切档触感反馈")
    }
    .accessibilityLabel("触控板切档触感反馈")
}
EOF
printf '# Ring\n- 通用设置：仅列其他开关\n' > "$f22/README.md"
expect_refusal "README.md 缺少与设置页一致的触感标题" "$f22/Sources" "$f22/Tests" "$f22/README.md"

# 24. RingHapticFeedbackPerforming 协议注释漏提 outer-arc -> 拒绝。
f23="$WORK/stale-haptic-protocol-doc"
mkdir -p "$f23/Sources/RingCore" "$f23/Tests/RingCoreTests"
cat > "$f23/Sources/RingCore/RingHapticFeedback.swift" <<'EOF'
import Foundation
/// Performs tactile selection feedback when entering a configured slot.
public protocol RingHapticFeedbackPerforming {
    func performSelectionFeedback()
}
EOF
expect_refusal "RingHapticFeedbackPerforming 协议注释缺少 outer-arc 说明" "$f23/Sources" "$f23/Tests"

# 25. Tests/ 直接使用 FileManager.default.temporaryDirectory -> 拒绝。
f24="$WORK/test-system-tempdir"
mkdir -p "$f24/Sources/RingCore" "$f24/Tests/RingAppTests"
printf 'import Foundation\nlet dir = FileManager.default.temporaryDirectory\n' > "$f24/Tests/RingAppTests/BadTempTests.swift"
expect_refusal "Tests 直接使用 FileManager.default.temporaryDirectory" "$f24/Sources" "$f24/Tests"

# 26. Tests/ 直接使用 NSTemporaryDirectory() -> 拒绝。
f25="$WORK/test-ns-tempdir"
mkdir -p "$f25/Sources/RingCore" "$f25/Tests/RingCoreTests"
printf 'import Foundation\nlet dir = NSTemporaryDirectory()\n' > "$f25/Tests/RingCoreTests/BadNSTempTests.swift"
expect_refusal "Tests 直接使用 NSTemporaryDirectory()" "$f25/Sources" "$f25/Tests"

# 27. Tests/ 仅在注释中提及 temporaryDirectory 并调用 testScratchDirectory() -> 通过。
f26="$WORK/test-valid-scratch"
mkdir -p "$f26/Sources/RingCore" "$f26/Tests/RingAppTests"
cat > "$f26/Tests/RingAppTests/GoodScratchTests.swift" <<'EOF'
import Foundation
// Never use FileManager.default.temporaryDirectory; keep artifacts inside build/test-data.
let dir = testScratchDirectory()
EOF
expect_pass "Tests 使用 testScratchDirectory() 且注释提及 temporaryDirectory" "$f26/Sources" "$f26/Tests"

# 28. 非 RingMaterialTheme.swift 文件重复硬编码深色陶瓷色板 -> 拒绝。
f27="$WORK/duplicated-dark-palette"
mkdir -p "$f27/Sources/RingApp" "$f27/Tests/RingCoreTests"
printf 'let top = NSColor(srgbRed: 0x2F / 255, green: 0x2E / 255, blue: 0x2C / 255, alpha: 1)\n' > "$f27/Sources/RingApp/DuplicateDarkPlateView.swift"
expect_refusal "非主题文件重复硬编码深色陶瓷色板" "$f27/Sources" "$f27/Tests"

# 29. RingPanel.swift 空位深色孔洞色（非陶瓷主色板）与 AppearanceMode+AppKit.swift 合法构造 NSAppearance -> 通过。
f28="$WORK/valid-appearance-and-empty-well"
mkdir -p "$f28/Sources/RingApp" "$f28/Tests/RingCoreTests"
printf 'let emptyWellDark = NSColor(srgbRed: 0x31 / 255, green: 0x2F / 255, blue: 0x2D / 255, alpha: 1)\n' > "$f28/Sources/RingApp/RingPanel.swift"
printf 'let light = NSAppearance(named: .aqua)\nlet dark = NSAppearance(named: .darkAqua)\n' > "$f28/Sources/RingApp/AppearanceMode+AppKit.swift"
expect_pass "合法深色空位色与 AppearanceMode+AppKit.swift 构造 NSAppearance" "$f28/Sources" "$f28/Tests"

# 30. 非 AppearanceMode+AppKit.swift 直接构造 NSAppearance(named: .aqua) -> 拒绝。
f29="$WORK/hardcoded-nsappearance"
mkdir -p "$f29/Sources/RingApp" "$f29/Tests/RingCoreTests"
printf 'window.appearance = NSAppearance(named: .aqua)\n' > "$f29/Sources/RingApp/UpdatePromptView.swift"
expect_refusal "业务视图直接调用 NSAppearance(named: .aqua)" "$f29/Sources" "$f29/Tests"

# 31. 非 SettingsTheme.swift 手工复制设置页分段胶囊轨道 -> 拒绝。
f30="$WORK/duplicated-segmented-track"
mkdir -p "$f30/Sources/RingApp" "$f30/Tests/RingCoreTests"
printf '.strokeBorder(HTMLSpecs.controlTrackBorder, lineWidth: 1)\n' > "$f30/Sources/RingApp/SettingsView.swift"
expect_refusal "设置页手工复制分段胶囊轨道（未使用 SettingsSegmentedControl）" "$f30/Sources" "$f30/Tests"

# 32. 本地化触感 key 写法：标题/Toggle/accessibilityLabel key 一致且词条表与 README 对齐 -> 通过。
f31="$WORK/valid-localized-haptic"
mkdir -p "$f31/Sources/RingApp" "$f31/Sources/RingCore" "$f31/Tests/RingCoreTests"
cat > "$f31/Sources/RingCore/RingStrings+Settings.swift" <<'EOF'
public enum RingSettingsStringKey: String {
    case generalHapticTitle
    case generalHapticSubtitle
    var pair: LocalizedPair {
        switch self {
        case .generalHapticTitle:
            return LocalizedPair(zh: "触控板切档触感反馈", en: "Trackpad Haptic Feedback")
        case .generalHapticSubtitle:
            return LocalizedPair(zh: "划过主环槽位或外弧文件夹子项时触发", en: "Detent across main-ring slots or outer-arc items")
        }
    }
}
EOF
cat > "$f31/Sources/RingApp/SettingsRootView.swift" <<'EOF'
HStack(alignment: .center) {
    VStack(alignment: .leading, spacing: 3) {
        Text(RingLocalization.text(.generalHapticTitle))
        Text(RingLocalization.text(.generalHapticSubtitle))
    }
    Toggle(isOn: Binding(get: { model.hapticFeedbackEnabled }, set: { _ in })) {
        Text(RingLocalization.text(.generalHapticTitle))
    }
    .accessibilityLabel(RingLocalization.text(.generalHapticTitle))
}
EOF
printf '# Ring\n- 通用设置：「触控板切档触感反馈」\n' > "$f31/README.md"
expect_pass "本地化触感 key 与词条表/README 完整对齐" "$f31/Sources" "$f31/Tests" "$f31/README.md"

# 33. 本地化触感 key 不一致（accessibilityLabel 用了另一个 key）-> 拒绝。
f32="$WORK/mismatched-localized-haptic-key"
mkdir -p "$f32/Sources/RingApp" "$f32/Sources/RingCore" "$f32/Tests/RingCoreTests"
cp "$f31/Sources/RingCore/RingStrings+Settings.swift" "$f32/Sources/RingCore/RingStrings+Settings.swift"
cat > "$f32/Sources/RingApp/SettingsRootView.swift" <<'EOF'
HStack(alignment: .center) {
    VStack(alignment: .leading, spacing: 3) {
        Text(RingLocalization.text(.generalHapticTitle))
        Text(RingLocalization.text(.generalHapticSubtitle))
    }
    Toggle(isOn: Binding(get: { model.hapticFeedbackEnabled }, set: { _ in })) {
        Text(RingLocalization.text(.generalHapticTitle))
    }
    .accessibilityLabel(RingLocalization.text(.generalReturnPreviousTitle))
}
EOF
cp "$f31/README.md" "$f32/README.md"
expect_refusal "本地化触感 key 与 accessibilityLabel key 不一致" "$f32/Sources" "$f32/Tests" "$f32/README.md"

# 34. 本地化触感英文副标题漏提 outer-arc / outer arc -> 拒绝。
f33="$WORK/missing-localized-en-outer-arc"
mkdir -p "$f33/Sources/RingApp" "$f33/Sources/RingCore" "$f33/Tests/RingCoreTests"
cat > "$f33/Sources/RingCore/RingStrings+Settings.swift" <<'EOF'
public enum RingSettingsStringKey: String {
    case generalHapticTitle
    case generalHapticSubtitle
    var pair: LocalizedPair {
        switch self {
        case .generalHapticTitle:
            return LocalizedPair(zh: "触控板切档触感反馈", en: "Trackpad Haptic Feedback")
        case .generalHapticSubtitle:
            return LocalizedPair(zh: "划过主环槽位或外弧文件夹子项时触发", en: "Detent across main-ring slots")
        }
    }
}
EOF
cp "$f31/Sources/RingApp/SettingsRootView.swift" "$f33/Sources/RingApp/SettingsRootView.swift"
cp "$f31/README.md" "$f33/README.md"
expect_refusal "本地化触感英文副标题缺少 outer-arc/outer arc" "$f33/Sources" "$f33/Tests" "$f33/README.md"

# 34b. 本地化触感中文副标题漏提「外弧」-> 拒绝。
f33b="$WORK/missing-localized-zh-outer-arc"
mkdir -p "$f33b/Sources/RingApp" "$f33b/Sources/RingCore" "$f33b/Tests/RingCoreTests"
cat > "$f33b/Sources/RingCore/RingStrings+Settings.swift" <<'EOF'
public enum RingSettingsStringKey: String {
    case generalHapticTitle
    case generalHapticSubtitle
    var pair: LocalizedPair {
        switch self {
        case .generalHapticTitle:
            return LocalizedPair(zh: "触控板切档触感反馈", en: "Trackpad Haptic Feedback")
        case .generalHapticSubtitle:
            return LocalizedPair(zh: "划过主环槽位时触发", en: "Detent across main-ring slots or outer-arc items")
        }
    }
}
EOF
cp "$f31/Sources/RingApp/SettingsRootView.swift" "$f33b/Sources/RingApp/SettingsRootView.swift"
cp "$f31/README.md" "$f33b/README.md"
expect_refusal "本地化触感中文副标题缺少外弧说明" "$f33b/Sources" "$f33b/Tests" "$f33b/README.md"

# 35. 本地化词条表包含过时文案「触控板轻微震动反馈」-> 拒绝。
f34="$WORK/stale-localized-haptic-copy"
mkdir -p "$f34/Sources/RingApp" "$f34/Sources/RingCore" "$f34/Tests/RingCoreTests"
printf 'case .oldHaptic: return LocalizedPair(zh: "触控板轻微震动反馈", en: "Haptic")\n' > "$f34/Sources/RingCore/RingStrings+Settings.swift"
expect_refusal "RingStrings+*.swift 包含过时触感文案" "$f34/Sources" "$f34/Tests"

rm -rf "$WORK"

if [ "$failures" -eq 0 ]; then
    echo "== $checks 项代码卫生门禁检查全部通过"
else
    echo "== 失败 $failures 项（共 $checks 项检查）"
    exit 1
fi
