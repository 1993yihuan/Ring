#!/bin/bash
# Tests scripts/clean-dev-builds.sh in an isolated directory under build/tmp so the
# real build/ directory and build/Ring.app are never touched.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build/tmp/clean-dev-builds-test"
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

FAKE_BUILD="$WORK/build"
mkdir -p \
    "$FAKE_BUILD/Ring.app/Contents/MacOS" \
    "$FAKE_BUILD/Ring.app.pre-0.3.9" \
    "$FAKE_BUILD/scratch-test" \
    "$FAKE_BUILD/clang-module-cache" \
    "$FAKE_BUILD/old-feature-verify" \
    "$FAKE_BUILD/v0.3.7-dev" \
    "$FAKE_BUILD/preview-live/Ring.app/Contents/MacOS"
printf 'live-app' > "$FAKE_BUILD/Ring.app/Contents/MacOS/Ring"
printf 'preview-app' > "$FAKE_BUILD/preview-live/Ring.app/Contents/MacOS/Ring"
printf 'stale-log' > "$FAKE_BUILD/old-build.log"

MOCK_PS="42424 ${FAKE_BUILD}/preview-live/Ring.app/Contents/MacOS/Ring"

# 1. Dry-run 不删除任何文件。
RING_CLEAN_BUILD_DIR="$FAKE_BUILD" RING_CLEAN_PROCESS_LIST="$MOCK_PS" \
    "$ROOT/scripts/clean-dev-builds.sh" >/dev/null
if [ -d "$FAKE_BUILD/old-feature-verify" ] && [ -f "$FAKE_BUILD/old-build.log" ]; then
    check "默认 dry-run 不删除任何文件" 1
else
    check "默认 dry-run 不删除任何文件" 0
fi

# 2. --apply 删除过期目录与旧日志，但保留 Ring.app、主缓存、历史备份与运行中体验包。
apply_out="$(RING_CLEAN_BUILD_DIR="$FAKE_BUILD" RING_CLEAN_PROCESS_LIST="$MOCK_PS" \
    "$ROOT/scripts/clean-dev-builds.sh" --apply)"
if [ ! -e "$FAKE_BUILD/old-feature-verify" ] \
    && [ ! -e "$FAKE_BUILD/v0.3.7-dev" ] \
    && [ ! -e "$FAKE_BUILD/old-build.log" ] \
    && [ -f "$FAKE_BUILD/Ring.app/Contents/MacOS/Ring" ] \
    && [ -d "$FAKE_BUILD/scratch-test" ] \
    && [ -d "$FAKE_BUILD/clang-module-cache" ] \
    && [ -d "$FAKE_BUILD/Ring.app.pre-0.3.9" ] \
    && [ -f "$FAKE_BUILD/preview-live/Ring.app/Contents/MacOS/Ring" ] \
    && printf '%s' "$apply_out" | grep -Fq "preview-live"; then
    check "--apply 仅清理过期条目并保留 Ring.app、主缓存、默认备份与运行中体验包" 1
else
    check "--apply 仅清理过期条目并保留 Ring.app、主缓存、默认备份与运行中体验包" 0
fi

# 3. 进程退出后，--apply 可正常清理此前跳过的体验包。
RING_CLEAN_BUILD_DIR="$FAKE_BUILD" RING_CLEAN_PROCESS_LIST="" \
    "$ROOT/scripts/clean-dev-builds.sh" --apply >/dev/null
if [ ! -e "$FAKE_BUILD/preview-live" ] && [ -f "$FAKE_BUILD/Ring.app/Contents/MacOS/Ring" ]; then
    check "进程退出后可安全清理体验包且仍保护 Ring.app" 1
else
    check "进程退出后可安全清理体验包且仍保护 Ring.app" 0
fi

# 4. --apply --include-backups 清理历史备份但依然保护 Ring.app。
RING_CLEAN_BUILD_DIR="$FAKE_BUILD" RING_CLEAN_PROCESS_LIST="" \
    "$ROOT/scripts/clean-dev-builds.sh" --apply --include-backups >/dev/null
if [ ! -e "$FAKE_BUILD/Ring.app.pre-0.3.9" ] && [ -f "$FAKE_BUILD/Ring.app/Contents/MacOS/Ring" ]; then
    check "--include-backups 可清理历史备份且仍保护 Ring.app" 1
else
    check "--include-backups 可清理历史备份且仍保护 Ring.app" 0
fi

# 5. 拒绝项目外路径。
set +e
RING_CLEAN_BUILD_DIR="/tmp" RING_CLEAN_PROCESS_LIST="" \
    "$ROOT/scripts/clean-dev-builds.sh" >/dev/null 2>&1
outside_code=$?
set -e
if [ "$outside_code" -eq 2 ]; then
    check "拒绝项目外目录（/tmp，exit=2）" 1
else
    check "拒绝项目外目录（/tmp，exit=2）" 0 "退出码 ${outside_code}"
fi

rm -rf "$WORK"

if [ "$failures" -eq 0 ]; then
    echo "== $checks 项安全清理脚本检查全部通过"
else
    echo "== 失败 $failures 项（共 $checks 项检查）"
    exit 1
fi
