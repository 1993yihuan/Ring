#!/bin/bash
# Runs the reproducible test suite with all caches inside the project.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"
export TMPDIR="$BUILD/tmp"
export CLANG_MODULE_CACHE_PATH="$BUILD/clang-module-cache"
export SWIFT_MODULE_CACHE_PATH="$BUILD/swift-module-cache"
mkdir -p "$TMPDIR" "$CLANG_MODULE_CACHE_PATH" "$SWIFT_MODULE_CACHE_PATH"
# Setting TMPDIR does not move FileManager.temporaryDirectory in this process (measured).
# The test target also falls back to <project>/build/test-data on its own, so this
# variable only pins the location explicitly.
export RING_TEST_DATA_DIR="$BUILD/test-data"
mkdir -p "$RING_TEST_DATA_DIR"
rm -rf "$RING_TEST_DATA_DIR"/RingTests-* 2>/dev/null || true

swift test --scratch-path "$BUILD/scratch-test" \
    --cache-path "$BUILD/swiftpm-cache" \
    --config-path "$BUILD/swiftpm-config" \
    --security-path "$BUILD/swiftpm-security" \
    -Xswiftc -warnings-as-errors 2>&1 | tee "$BUILD/test.log"

# RingCoreTests only links RingCore; build the executable target too so RingApp
# compile errors and StrictConcurrency warnings are caught locally and in PR CI
# instead of waiting for a release tag.
swift build --scratch-path "$BUILD/scratch-test" \
    --cache-path "$BUILD/swiftpm-cache" \
    --config-path "$BUILD/swiftpm-config" \
    --security-path "$BUILD/swiftpm-security" \
    -Xswiftc -warnings-as-errors 2>&1 | tee -a "$BUILD/test.log"

# The release body is hand-written per version, so its format needs the same gate as the
# code: a missing or malformed docs/release-notes/<tag>.md must fail before publishing.
./scripts/test-release-notes.sh

# Info.plist, release notes, and website/ versions must stay in lockstep.
./scripts/test-version-parity.sh

# Keep RingCore import boundaries and single-file size ratchets enforced.
./scripts/test-code-hygiene.sh

# Verify the whitelisted dev-build cleaner without touching real build artifacts.
./scripts/test-clean-dev-builds.sh

# Verify headless DMG background generation, .DS_Store layout, and guard rejections.
./scripts/test-dmg-layout.sh
