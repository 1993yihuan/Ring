#!/bin/bash
# Verifies version parity across Packaging/Info.plist, docs/release-notes/,
# website/index.html, and website/app.js.
#
# Usage:
#   scripts/check-version-parity.sh            # uses Info.plist version as source of truth
#   scripts/check-version-parity.sh v0.3.10    # also requires tag to match Info.plist
#
# Exits 2 on any mismatch or missing file so CI and release.yml fail fast before packaging.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLIST="${RING_INFO_PLIST:-$ROOT/Packaging/Info.plist}"
WEBSITE_DIR="${RING_WEBSITE_DIR:-$ROOT/website}"
NOTES_DIR="${RING_RELEASE_NOTES_DIR:-$ROOT/docs/release-notes}"
TAG_ARG="${1:-}"

fail() {
    echo "版本一致性校验失败：$1" >&2
    exit 2
}

if [ "$#" -gt 1 ]; then
    fail "用法：scripts/check-version-parity.sh [vX.Y.Z]"
fi

if [ -n "$TAG_ARG" ] && [[ ! "$TAG_ARG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    fail "标签「${TAG_ARG}」不是 vX.Y.Z 格式"
fi

[ -f "$PLIST" ] || fail "缺少 Info.plist：${PLIST}"
index_html="$WEBSITE_DIR/index.html"
app_js="$WEBSITE_DIR/app.js"
[ -f "$index_html" ] || fail "缺少官网首页：${index_html}"
[ -f "$app_js" ] || fail "缺少官网脚本：${app_js}"

plist_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST" 2>/dev/null || true)"
plist_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST" 2>/dev/null || true)"

[[ "$plist_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || fail "Info.plist 的 CFBundleShortVersionString 非法：「${plist_version}」"
[[ "$plist_build" =~ ^[1-9][0-9]*$ ]] \
    || fail "Info.plist 的 CFBundleVersion 必须是正整数：「${plist_build}」"

if [ -n "$TAG_ARG" ]; then
    tag_version="${TAG_ARG#v}"
    if [ "$tag_version" != "$plist_version" ]; then
        fail "标签 ${TAG_ARG} 与 Info.plist 版本 ${plist_version} 不一致"
    fi
fi

expected_version="$plist_version"
expected_tag="v${expected_version}"

# 1. 对应版本发布说明必须存在且格式合规。
if ! RING_RELEASE_NOTES_DIR="$NOTES_DIR" "$ROOT/scripts/release-notes.sh" "$expected_tag" >/dev/null 2>&1; then
    fail "缺少或格式错误：${NOTES_DIR}/${expected_tag}.md"
fi

# 2. website/app.js 的 BASELINE_VERSION 与基线注释必须与当前版本一致。
js_baseline="$(sed -nE 's/^[[:space:]]*var[[:space:]]+BASELINE_VERSION[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$app_js" | head -n 1)"
if [ "$js_baseline" != "$expected_version" ]; then
    fail "website/app.js 的 BASELINE_VERSION 为「${js_baseline:-<缺失>}」，应为「${expected_version}」"
fi

stale_js_comments="$(grep -nEo 'baseline [0-9]+\.[0-9]+\.[0-9]+' "$app_js" | grep -v "baseline ${expected_version}$" || true)"
if [ -n "$stale_js_comments" ]; then
    fail "website/app.js 存在过时基线版本注释：$(printf '%s' "$stale_js_comments" | tr '\n' '; ')"
fi

# 3. website/index.html 的版本展示与双架构 DMG 下载链接必须全部指向当前版本且无旧版残留。
as_expected="releases/download/${expected_tag}/Ring-${expected_version}-apple-silicon.dmg"
intel_expected="releases/download/${expected_tag}/Ring-${expected_version}-intel.dmg"

as_count="$(grep -cF "$as_expected" "$index_html" || true)"
intel_count="$(grep -cF "$intel_expected" "$index_html" || true)"
[ "$as_count" -ge 1 ] || fail "website/index.html 缺少 Apple 芯片版下载链接：${as_expected}"
[ "$intel_count" -ge 1 ] || fail "website/index.html 缺少 Intel 版下载链接：${intel_expected}"

for attr in data-version-meta data-version-compact data-version-short; do
    line="$(grep -n "$attr" "$index_html" | head -n 1 || true)"
    [ -n "$line" ] || fail "website/index.html 缺少 ${attr} 版本展示节点"
    if ! grep -qF "$expected_tag" <<< "$line"; then
        fail "website/index.html 的 ${attr} 未指向 ${expected_tag}：${line}"
    fi
done

stale_html_tags="$(grep -nEo 'v[0-9]+\.[0-9]+\.[0-9]+' "$index_html" | grep -v ":${expected_tag}$" || true)"
if [ -n "$stale_html_tags" ]; then
    fail "website/index.html 存在过时版本标签：$(printf '%s' "$stale_html_tags" | tr '\n' '; ')"
fi

stale_html_dmgs="$(grep -nEo 'Ring-[0-9]+\.[0-9]+\.[0-9]+-(apple-silicon|intel)\.dmg' "$index_html" | grep -v ":Ring-${expected_version}-" || true)"
if [ -n "$stale_html_dmgs" ]; then
    fail "website/index.html 存在过时 DMG 文件名：$(printf '%s' "$stale_html_dmgs" | tr '\n' '; ')"
fi

echo "OK version parity: ${expected_tag} (build ${plist_build}, Apple Silicon x${as_count}, Intel x${intel_count})"
