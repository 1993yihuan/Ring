#!/bin/bash
# Tests scripts/check-version-parity.sh against both the live repository and synthetic
# mismatch fixtures inside build/tmp so no real project file is modified.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build/tmp/version-parity-test"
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

make_fixture() {
    local dir="$1"
    rm -rf "$dir"
    mkdir -p "$dir/website" "$dir/notes"
    cp "$ROOT/Packaging/Info.plist" "$dir/Info.plist"
    cp "$ROOT/website/index.html" "$dir/website/index.html"
    cp "$ROOT/website/app.js" "$dir/website/app.js"
    local ver
    ver="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$dir/Info.plist")"
    cp "$ROOT/docs/release-notes/v${ver}.md" "$dir/notes/v${ver}.md"
}

expect_refusal() {
    local name="$1" dir="$2" tag="${3:-}" code stderr_text
    set +e
    if [ -n "$tag" ]; then
        RING_INFO_PLIST="$dir/Info.plist" \
        RING_WEBSITE_DIR="$dir/website" \
        RING_RELEASE_NOTES_DIR="$dir/notes" \
            "$ROOT/scripts/check-version-parity.sh" "$tag" >/dev/null 2>"$WORK/stderr"
        code=$?
    else
        RING_INFO_PLIST="$dir/Info.plist" \
        RING_WEBSITE_DIR="$dir/website" \
        RING_RELEASE_NOTES_DIR="$dir/notes" \
            "$ROOT/scripts/check-version-parity.sh" >/dev/null 2>"$WORK/stderr"
        code=$?
    fi
    set -e
    stderr_text="$(cat "$WORK/stderr")"
    if [ "$code" -eq 2 ] && [ -n "$stderr_text" ]; then
        check "${name}（exit=2）" 1 "$(printf '%s' "$stderr_text" | tail -1)"
    else
        check "${name}（exit=2）" 0 "退出码 ${code}，stderr=${stderr_text}"
    fi
}

# 1. 真实仓库当前版本基线通过（含无参数与显式 tag 模式）。
live_ver="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Packaging/Info.plist")"
if output="$("$ROOT/scripts/check-version-parity.sh" 2>&1)"; then
    check "仓库当前版本一致性（无参数）" 1 "$output"
else
    check "仓库当前版本一致性（无参数）" 0 "$output"
fi

if output="$("$ROOT/scripts/check-version-parity.sh" "v${live_ver}" 2>&1)"; then
    check "仓库当前版本一致性（显式 tag v${live_ver}）" 1 "$output"
else
    check "仓库当前版本一致性（显式 tag v${live_ver}）" 0 "$output"
fi

# 2. 标签与 Info.plist 不一致 -> 拒绝。
f1="$WORK/tag-mismatch"
make_fixture "$f1"
expect_refusal "标签与 Info.plist 版本不一致" "$f1" "v9.9.9"

# 3. 缺少对应版本的发布说明 -> 拒绝。
f2="$WORK/missing-notes"
make_fixture "$f2"
rm -f "$f2/notes/v${live_ver}.md"
expect_refusal "缺少当前版本发布说明" "$f2"

# 4. website/app.js BASELINE_VERSION 滞后 -> 拒绝。
f3="$WORK/stale-app-js"
make_fixture "$f3"
sed -i '' "s/BASELINE_VERSION = \"${live_ver}\"/BASELINE_VERSION = \"0.0.1\"/" "$f3/website/app.js"
expect_refusal "website/app.js BASELINE_VERSION 滞后" "$f3"

# 5. website/app.js 基线注释残留旧版本 -> 拒绝。
f4="$WORK/stale-app-js-comment"
make_fixture "$f4"
sed -i '' "s/baseline ${live_ver}/baseline 0.0.1/" "$f4/website/app.js"
expect_refusal "website/app.js 基线注释残留旧版本" "$f4"

# 6. website/index.html DMG 链接残留旧版本 -> 拒绝。
f5="$WORK/stale-index-dmg"
make_fixture "$f5"
sed -i '' "s/Ring-${live_ver}-intel.dmg/Ring-0.0.1-intel.dmg/" "$f5/website/index.html"
expect_refusal "website/index.html DMG 链接残留旧版本" "$f5"

# 7. website/index.html 展示版本标签残留旧版本 -> 拒绝。
f6="$WORK/stale-index-label"
make_fixture "$f6"
sed -i '' "s/data-version-short>v${live_ver}/data-version-short>v0.0.1/" "$f6/website/index.html"
expect_refusal "website/index.html 展示版本标签残留旧版本" "$f6"

rm -rf "$WORK"

if [ "$failures" -eq 0 ]; then
    echo "== $checks 项版本一致性检查全部通过"
else
    echo "== 失败 $failures 项（共 $checks 项检查）"
    exit 1
fi
