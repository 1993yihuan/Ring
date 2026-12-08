#!/bin/bash
# Safely cleans stale development/verification artifacts inside <project>/build.
#
# Defaults to dry-run (read-only preview). Pass --apply to actually delete.
# Permanently protects build/Ring.app, core SwiftPM/module caches, and any
# candidate directory currently executing a live process.
# Historical Ring.app.pre-* / Ring.app.backup-* copies are also kept unless
# --include-backups is explicitly passed.
#
# Usage:
#   scripts/clean-dev-builds.sh [--dry-run | --apply] [--include-backups]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${RING_CLEAN_BUILD_DIR:-$ROOT/build}"

# shellcheck source=lib/output-guard.sh
source "$ROOT/scripts/lib/output-guard.sh"

mode="dry-run"
include_backups=0

for arg in "$@"; do
    case "$arg" in
        --dry-run)         mode="dry-run" ;;
        --apply)           mode="apply" ;;
        --include-backups) include_backups=1 ;;
        -h|--help)
            echo "用法：scripts/clean-dev-builds.sh [--dry-run | --apply] [--include-backups]"
            exit 0 ;;
        *)
            echo "未知参数：${arg}" >&2
            exit 2 ;;
    esac
done

if ! ring_guard_output_dir "$ROOT" "$BUILD_DIR"; then
    echo "==> 已拒绝清理：目标目录必须在 ${ROOT} 内（got: ${BUILD_DIR}）" >&2
    exit 2
fi

if [ ! -d "$BUILD_DIR" ]; then
    echo "目录不存在，无需清理：${BUILD_DIR}"
    exit 0
fi

is_protected() {
    local name="$1"
    case "$name" in
        Ring.app|scratch-test|scratch-release|swiftpm-cache|swiftpm-config|swiftpm-security|clang-module-cache|swift-module-cache|tmp|test-data|test.log|.DS_Store)
            return 0 ;;
        Ring.app.pre-*|Ring.app.backup-*)
            if [ "$include_backups" -eq 0 ]; then
                return 0
            fi
            return 1 ;;
        *)
            return 1 ;;
    esac
}

if [ -n "${RING_CLEAN_PROCESS_LIST+x}" ]; then
    process_snapshot="$RING_CLEAN_PROCESS_LIST"
else
    process_snapshot="$(ps -axww -o pid=,command= 2>/dev/null || true)"
fi

running_pid_inside() {
    local target="$1"
    local canonical=""
    if [ -d "$target" ]; then
        canonical="$(cd "$target" 2>/dev/null && pwd -P || true)"
    fi
    printf '%s\n' "$process_snapshot" | awk -v p1="${target%/}/" -v p2="${canonical:+${canonical%/}/}" -v self="$$" '
        {
            pid = $1
            if (pid == "" || pid == self) next
            cmd = $0
            sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "", cmd)
            if (index(cmd, p1) > 0 || (p2 != "" && index(cmd, p2) > 0)) {
                print pid
                exit 0
            }
        }
    '
}

candidates=()
active_skipped=()
protected_count=0
total_kb=0

while IFS= read -r name; do
    [ -n "$name" ] || continue
    if is_protected "$name"; then
        protected_count=$((protected_count + 1))
    else
        live_pid="$(running_pid_inside "$BUILD_DIR/$name")"
        if [ -n "$live_pid" ]; then
            protected_count=$((protected_count + 1))
            active_skipped+=("${name}（运行中 PID ${live_pid}）")
            continue
        fi
        candidates+=("$name")
        kb="$(du -sk "$BUILD_DIR/$name" 2>/dev/null | awk '{print $1+0}')"
        total_kb=$((total_kb + kb))
    fi
done < <(LC_ALL=C ls -1A "$BUILD_DIR")

format_size() {
    local kb="$1"
    if [ "$kb" -ge 1048576 ]; then
        awk -v kb="$kb" 'BEGIN { printf "%.2f GB", kb / 1048576 }'
    elif [ "$kb" -ge 1024 ]; then
        awk -v kb="$kb" 'BEGIN { printf "%.1f MB", kb / 1024 }'
    else
        printf '%d KB' "$kb"
    fi
}

size_human="$(format_size "$total_kb")"

report_active_skipped() {
    if [ "${#active_skipped[@]}" -gt 0 ]; then
        echo "已自动跳过正在运行的目录（避免删除运行中的程序包）："
        for item in "${active_skipped[@]}"; do
            printf '  [SKIP] %s\n' "$item"
        done
    fi
}

if [ "${#candidates[@]}" -eq 0 ]; then
    echo "无需清理：${BUILD_DIR} 中没有可安全删除的过期开发/验证条目（已保护 ${protected_count} 项）。"
    report_active_skipped
    exit 0
fi

if [ "$mode" = "dry-run" ]; then
    echo "[DRY-RUN] 目标目录：${BUILD_DIR}"
    echo "[DRY-RUN] 可清理 ${#candidates[@]} 项（约 ${size_human}），已保护 ${protected_count} 项（始终保护 Ring.app、主缓存与运行中程序；--include-backups=${include_backups}）"
    for name in "${candidates[@]}"; do
        item_kb="$(du -sk "$BUILD_DIR/$name" 2>/dev/null | awk '{print $1+0}')"
        printf '  %10s  %s\n' "$(format_size "$item_kb")" "$name"
    done
    report_active_skipped
    echo "确认无误后可追加 --apply 执行清理。"
else
    echo "[APPLY] 正在清理 ${BUILD_DIR} 中的 ${#candidates[@]} 项（约 ${size_human}）……"
    for name in "${candidates[@]}"; do
        target="$BUILD_DIR/$name"
        # Double-check every entry stays inside project root before deleting.
        # Regular files and symlinks guard their parent dir (and never follow symlinks);
        # directories guard the resolved directory itself.
        if [ -L "$target" ] || [ ! -d "$target" ]; then
            if ! ring_guard_output_dir "$ROOT" "$(dirname "$target")"; then
                echo "==> 已跳过不安全路径：${target}" >&2
                continue
            fi
            rm -f -- "$target"
        else
            if ! ring_guard_output_dir "$ROOT" "$target"; then
                echo "==> 已跳过不安全路径：${target}" >&2
                continue
            fi
            rm -rf -- "$target"
        fi
    done
    echo "[APPLY] 已清理 ${#candidates[@]} 项（释放约 ${size_human}），已保护 ${protected_count} 项（含 Ring.app）。"
    report_active_skipped
fi
