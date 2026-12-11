#!/bin/bash
# Generates a multi-resolution (1x + 2x Retina) TIFF background for the Ring DMG.
# Usage: scripts/make-dmg-background.sh <output.tiff>
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "usage: scripts/make-dmg-background.sh <output.tiff>" >&2
    exit 1
fi

output="$1"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"

export TMPDIR="${TMPDIR:-$BUILD/tmp}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$BUILD/clang-module-cache}"
export SWIFT_MODULE_CACHE_PATH="${SWIFT_MODULE_CACHE_PATH:-$BUILD/swift-module-cache}"
mkdir -p "$TMPDIR" "$CLANG_MODULE_CACHE_PATH" "$SWIFT_MODULE_CACHE_PATH"
mkdir -p "$(dirname -- "$output")"

work_dir="$(mktemp -d "${TMPDIR}/ring-dmg-bg.XXXXXX")"
cleanup() {
    rm -rf "$work_dir"
}
trap cleanup EXIT

png_1x="${work_dir}/background.png"
png_2x="${work_dir}/background@2x.png"

dmg_width=""
dmg_height=""
ring_x=""
ring_y=""
apps_x=""
apps_y=""
icon_size=""
while IFS='=' read -r key val; do
    case "$key" in
        WINDOW_WIDTH)   dmg_width="$val" ;;
        WINDOW_HEIGHT)  dmg_height="$val" ;;
        RING_APP_X)     ring_x="$val" ;;
        RING_APP_Y)     ring_y="$val" ;;
        APPLICATIONS_X) apps_x="$val" ;;
        APPLICATIONS_Y) apps_y="$val" ;;
        ICON_SIZE)      icon_size="$val" ;;
    esac
done < <(python3 "${ROOT}/scripts/lib/dmg-dsstore.py" layout-spec)

if [[ -z "$dmg_width" || -z "$dmg_height" || -z "$ring_x" || -z "$ring_y" || -z "$apps_x" || -z "$apps_y" || -z "$icon_size" ]]; then
    echo "Failed to load DMG layout geometry from scripts/lib/dmg-dsstore.py" >&2
    exit 1
fi

swift "${ROOT}/scripts/lib/render-dmg-background.swift" \
    "$png_1x" "$png_2x" \
    "$dmg_width" "$dmg_height" \
    "$ring_x" "$ring_y" \
    "$apps_x" "$apps_y" \
    "$icon_size"
tiffutil -cathidpicheck "$png_1x" "$png_2x" -out "$output" >/dev/null

if [[ ! -s "$output" ]]; then
    echo "Failed to generate DMG background TIFF: ${output}" >&2
    exit 1
fi
