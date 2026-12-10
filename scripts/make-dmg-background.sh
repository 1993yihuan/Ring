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

swift "${ROOT}/scripts/lib/render-dmg-background.swift" "$png_1x" "$png_2x"
tiffutil -cathidpicheck "$png_1x" "$png_2x" -out "$output" >/dev/null

if [[ ! -s "$output" ]]; then
    echo "Failed to generate DMG background TIFF: ${output}" >&2
    exit 1
fi
