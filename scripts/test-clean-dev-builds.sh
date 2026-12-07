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
    "$FAKE_BUILD/v0.3.7-dev"
printf 'live-app' > "$FAKE_BUILD/Ring.app/Contents/MacOS/Ring"
printf 'stale-log' > "$FAKE_BUILD/old-build.log"

# 1. Dry-run 不删除任何文件。
RING_CLEAN_BUILD_DIR="$FAKE_BUILD" "$ROOT/scripts/clean-dev-builds.sh" >/dev/null
if [ -d "$FAKE_BUILD/old-feature-verify" ] && [ -f "$FAKE_BUILD/old-build.log" ]; then
    check "默认 dry-run 不删除任何文件" 1
else
    check "默认 dry-run 不删除任何文件" 0
fi

# 2. --apply 删除过期目录与旧日志，但保留 Ring.app、主缓存和历史备份。
RING_CLEAN_BUILD_DIR="$FAKE_BUILD" "$ROOT/scripts/clean-dev-builds.sh" --apply >/dev/null
if [ ! -e "$FAKE_BUILD/old-feature-verify" ] \
    && [ ! -e "$FAKE_BUILD/v0.3.7-dev" ] \
    && [ ! -e "$FAKE_BUILD/old-build.log" ] \
    && [ -f "$FAKE_BUILD/Ring.app/Contents/MacOS/Ring" ] \
    && [ -d "$FAKE_BUILD/scratch-test" ] \
    && [ -d "$FAKE_BUILD/clang-module-cache" ] \
    && [ -d "$FAKE_BUILD/Ring.app.pre-0.3.9" ]; then
    check "--apply 仅清理过期条目并保留 Ring.app、主缓存与默认备份" 1
else
    check "--apply 仅清理过期条目并保留 Ring.app、主缓存与默认备份" 0
fi

# 3. --apply --include-backups 清理历史备份但依然保护 Ring.app。
RING_CLEAN_BUILD_DIR="$FAKE_BUILD" "$ROOT/scripts/clean-dev-builds.sh" --apply --include-backups >/dev/null
if [ ! -e "$FAKE_BUILD/Ring.app.pre-0.3.9" ] && [ -f "$FAKE_BUILD/Ring.app/Contents/MacOS/Ring" ]; then
    check "--include-backups 可清理历史备份且仍保护 Ring.app" 1
else
    check "--include-backups 可清理历史备份且仍保护 Ring.app" 0
fi

# 4. 拒绝项目外路径。
set +e
RING_CLEAN_BUILD_DIR="/tmp" "$ROOT/scripts/clean-dev-builds.sh" >/dev/null 2>&1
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
