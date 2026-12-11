#!/bin/bash
# Tests DMG background generation, headless .DS_Store writing/parsing, and layout verification
# inside build/tmp so no external directory or release artifact is touched.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build/tmp/dmg-layout-test"
rm -rf "$WORK"
mkdir -p "$WORK"

mountpoint=""
rw_mountpoint=""
cleanup() {
    for mp in "$mountpoint" "$rw_mountpoint"; do
        if [[ -n "$mp" ]]; then
            hdiutil detach "$mp" >/dev/null 2>&1 \
                || hdiutil detach -force "$mp" >/dev/null 2>&1 \
                || true
        fi
    done
    rm -rf "$WORK"
}
trap cleanup EXIT

checks=0
failures=0
check() {
    local name="$1" ok="$2" detail="${3:-}"
    checks=$((checks + 1))
    if [[ "$ok" == "1" ]]; then
        printf 'PASS %s%s\n' "$name" "${detail:+ — $detail}"
    else
        printf 'FAIL %s%s\n' "$name" "${detail:+ — $detail}" >&2
        failures=$((failures + 1))
    fi
}

# 1. Multi-resolution (1x + 2x) Retina TIFF generation aligned with dmg-dsstore.py layout-spec.
expected_w=""
expected_h=""
while IFS='=' read -r key val; do
    case "$key" in
        WINDOW_WIDTH)  expected_w="$val" ;;
        WINDOW_HEIGHT) expected_h="$val" ;;
    esac
done < <(python3 "$ROOT/scripts/lib/dmg-dsstore.py" layout-spec)
expected_w2=$((expected_w * 2))
expected_h2=$((expected_h * 2))

bg_tiff="$WORK/background.tiff"
"$ROOT/scripts/make-dmg-background.sh" "$bg_tiff"
tiff_info="$(tiffutil -info "$bg_tiff" 2>&1 || true)"
if [[ -s "$bg_tiff" ]] \
    && grep -Fq "Image Width: ${expected_w} Image Length: ${expected_h}" <<< "$tiff_info" \
    && grep -Fq "Image Width: ${expected_w2} Image Length: ${expected_h2}" <<< "$tiff_info"; then
    check "生成 1x/2x HiDPI 背景 TIFF（与 .DS_Store 几何一致）" 1 "${expected_w}x${expected_h} + ${expected_w2}x${expected_h2}"
else
    check "生成 1x/2x HiDPI 背景 TIFF（与 .DS_Store 几何一致）" 0 "$tiff_info"
fi

# 2. Headless UDRW -> .DS_Store -> UDZO creation and read-only mount verification.
stage="$WORK/stage"
mkdir -p "$stage/Ring.app/Contents/MacOS" "$stage/.background"
printf '#!/bin/sh\nexit 0\n' > "$stage/Ring.app/Contents/MacOS/Ring"
chmod +x "$stage/Ring.app/Contents/MacOS/Ring"
ln -s /Applications "$stage/Applications"
cp "$bg_tiff" "$stage/.background/background.tiff"

dmg_rw="$WORK/test-rw.dmg"
dmg_ro="$WORK/test-ro.dmg"
hdiutil create -volname "Ring" -srcfolder "$stage" -ov -fs HFS+ -format UDRW "$dmg_rw" >/dev/null

rw_mountpoint="$WORK/rw-mnt"
mkdir -p "$rw_mountpoint"
hdiutil attach -nobrowse -noautoopen -noverify -readwrite -mountpoint "$rw_mountpoint" "$dmg_rw" >/dev/null
chflags hidden "$rw_mountpoint/.background"
python3 "$ROOT/scripts/lib/dmg-dsstore.py" write "$rw_mountpoint" "Ring" ".background/background.tiff"
sync
hdiutil detach "$rw_mountpoint" >/dev/null
rw_mountpoint=""

hdiutil convert "$dmg_rw" -format UDZO -imagekey zlib-level=9 -o "$dmg_ro" >/dev/null

mountpoint="$WORK/ro-mnt"
mkdir -p "$mountpoint"
hdiutil attach -nobrowse -noautoopen -readonly -mountpoint "$mountpoint" "$dmg_ro" >/dev/null
if verify_out="$(python3 "$ROOT/scripts/lib/dmg-dsstore.py" verify "$mountpoint" ".background/background.tiff" 2>&1)"; then
    check "只读 UDZO DMG 挂载校验通过" 1 "$verify_out"
else
    check "只读 UDZO DMG 挂载校验通过" 0 "$verify_out"
fi
hdiutil detach "$mountpoint" >/dev/null
mountpoint=""

# 3. Negative checks against synthetic invalid layouts in a local directory.
bad_dir="$WORK/bad-layout"
cp -R "$stage" "$bad_dir"
chflags hidden "$bad_dir/.background"
python3 "$ROOT/scripts/lib/dmg-dsstore.py" write "$bad_dir" "Ring" ".background/background.tiff"

if python3 "$ROOT/scripts/lib/dmg-dsstore.py" verify "$bad_dir" ".background/background.tiff" >/dev/null 2>&1; then
    check "基准布局校验可复用" 1
else
    check "基准布局校验可复用" 0
fi

# 3a. Extra visible .app must be rejected.
mkdir -p "$bad_dir/Extra.app/Contents/MacOS"
if python3 "$ROOT/scripts/lib/dmg-dsstore.py" verify "$bad_dir" ".background/background.tiff" >/dev/null 2>&1; then
    check "拒绝包含多个顶层 .app 的布局" 0 "未报错"
else
    check "拒绝包含多个顶层 .app 的布局" 1
fi
rm -rf "$bad_dir/Extra.app"

# 3b. Missing Applications symlink must be rejected.
rm -f "$bad_dir/Applications"
if python3 "$ROOT/scripts/lib/dmg-dsstore.py" verify "$bad_dir" ".background/background.tiff" >/dev/null 2>&1; then
    check "拒绝缺少 Applications 软链接的布局" 0 "未报错"
else
    check "拒绝缺少 Applications 软链接的布局" 1
fi
ln -s /Applications "$bad_dir/Applications"

# 3c. Unhidden .background must be rejected.
chflags nohidden "$bad_dir/.background"
if python3 "$ROOT/scripts/lib/dmg-dsstore.py" verify "$bad_dir" ".background/background.tiff" >/dev/null 2>&1; then
    check "拒绝未隐藏 .background 的布局" 0 "未报错"
else
    check "拒绝未隐藏 .background 的布局" 1
fi
chflags hidden "$bad_dir/.background"

# 3d. Corrupt .DS_Store must be rejected.
printf 'broken' > "$bad_dir/.DS_Store"
if python3 "$ROOT/scripts/lib/dmg-dsstore.py" verify "$bad_dir" ".background/background.tiff" >/dev/null 2>&1; then
    check "拒绝损坏的 .DS_Store" 0 "未报错"
else
    check "拒绝损坏的 .DS_Store" 1
fi

# 3e. Background TIFF dimensions mismatched with .DS_Store geometry must be rejected.
python3 "$ROOT/scripts/lib/dmg-dsstore.py" write "$bad_dir" "Ring" ".background/background.tiff"
printf 'not-a-valid-tiff' > "$bad_dir/.background/background.tiff"
if python3 "$ROOT/scripts/lib/dmg-dsstore.py" verify "$bad_dir" ".background/background.tiff" >/dev/null 2>&1; then
    check "拒绝尺寸与 .DS_Store 不一致的背景 TIFF" 0 "未报错"
else
    check "拒绝尺寸与 .DS_Store 不一致的背景 TIFF" 1
fi

echo "----"
echo "passed=$((checks - failures)) failed=${failures}"
[[ "$failures" -eq 0 ]]
