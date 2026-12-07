import AppKit
import XCTest
@testable import RingCore

final class UpdateReminderTests: XCTestCase {
    private func makeCandidate(version: String = "0.3.13",
                               notes: String = "## 新增与改进\n\n- 新增更新提醒功能。\n\n## What's New & Improved\n\n- Added update reminders.") -> UpdateCandidate {
        let ver = SemanticVersion(string: version)!
        let asset = ReleaseAssetInfo(
            name: "Ring-\(version)-apple-silicon.dmg",
            size: 3_200_000,
            digest: "sha256:" + String(repeating: "ab", count: 32),
            browserDownloadURL: "https://github.com/1993yihuan/Ring/releases/download/v\(version)/Ring-\(version)-apple-silicon.dmg"
        )
        return UpdateCandidate(
            version: ver,
            notes: notes,
            asset: asset,
            digest: "sha256:" + String(repeating: "ab", count: 32)
        )
    }

    func testDefaultSettingsEnableAutoCheckEvery24HoursWith1HourFailureBackoff() {
        let settings = UpdateReminderSettings.standard
        XCTAssertTrue(settings.autoCheckEnabled)
        XCTAssertEqual(settings.checkIntervalSeconds, 24 * 60 * 60)
        XCTAssertEqual(settings.failureBackoffSeconds, 60 * 60)
        XCTAssertEqual(settings.remindLaterCooldownSeconds, 24 * 60 * 60)
        XCTAssertEqual(UpdateReminderState.empty.settings, settings)
    }

    func testBackgroundCheckThrottlingAndFailureBackoff() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Never checked -> should run immediately when autoCheckEnabled is true.
        XCTAssertTrue(UpdateReminderPolicy.shouldRunBackgroundCheck(now: t0, state: .empty))

        // Disabled -> never runs.
        var disabled = UpdateReminderState.empty
        disabled.settings.autoCheckEnabled = false
        XCTAssertFalse(UpdateReminderPolicy.shouldRunBackgroundCheck(now: t0, state: disabled))

        // Checked at t0 -> throttled before 24h, allowed at exactly 24h.
        let checked = UpdateReminderPolicy.recordingBackgroundSuccess(
            state: .empty,
            outcome: .upToDate(current: SemanticVersion(major: 0, minor: 3, patch: 12)),
            etag: "\"etag-1\"",
            currentVersion: SemanticVersion(major: 0, minor: 3, patch: 12),
            now: t0
        )
        XCTAssertFalse(UpdateReminderPolicy.shouldRunBackgroundCheck(now: t0.addingTimeInterval(23 * 3600), state: checked))
        XCTAssertTrue(UpdateReminderPolicy.shouldRunBackgroundCheck(now: t0.addingTimeInterval(24 * 3600), state: checked))

        // Failed at t0 + 24h -> backed off for 1h, allowed after 1h.
        let failedAt = t0.addingTimeInterval(24 * 3600)
        let failed = UpdateReminderPolicy.recordingBackgroundFailure(state: checked, now: failedAt)
        XCTAssertFalse(UpdateReminderPolicy.shouldRunBackgroundCheck(now: failedAt.addingTimeInterval(3599), state: failed))
        XCTAssertTrue(UpdateReminderPolicy.shouldRunBackgroundCheck(now: failedAt.addingTimeInterval(3600), state: failed))

        // Manual or background success after failure clears failure backoff and resets 24h timer.
        let recoveredAt = failedAt.addingTimeInterval(120)
        let recovered = UpdateReminderPolicy.recordingManualSuccess(
            state: failed,
            outcome: .upToDate(current: SemanticVersion(major: 0, minor: 3, patch: 12)),
            etag: "\"etag-2\"",
            currentVersion: SemanticVersion(major: 0, minor: 3, patch: 12),
            now: recoveredAt
        )
        XCTAssertNil(recovered.lastFailedAt)
        XCTAssertFalse(UpdateReminderPolicy.shouldRunBackgroundCheck(now: recoveredAt.addingTimeInterval(3600), state: recovered))
        XCTAssertTrue(UpdateReminderPolicy.shouldRunBackgroundCheck(now: recoveredAt.addingTimeInterval(24 * 3600), state: recovered))
    }

    func testPresentationFirstDiscoveryRemindLaterCooldownAndSkipLifecycle() {
        let current = SemanticVersion(major: 0, minor: 3, patch: 12)
        let candidate13 = makeCandidate(version: "0.3.13")
        let candidate14 = makeCandidate(version: "0.3.14")
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // 1. First discovery shows all badges AND prompt window.
        let first = UpdateReminderPolicy.presentation(for: candidate13, currentVersion: current, now: t0, state: .empty)
        XCTAssertEqual(first.availableCandidate, candidate13)
        XCTAssertTrue(first.showStatusBadge)
        XCTAssertTrue(first.showDockBadge)
        XCTAssertTrue(first.showAboutBadge)
        XCTAssertTrue(first.shouldShowPromptWindow)

        // 2. "Remind later" keeps badges but suppresses prompt window for 24h.
        let remindedState = UpdateReminderPolicy.recordingRemindLater(state: .empty, version: candidate13.version, now: t0)
        let duringCooldown = UpdateReminderPolicy.presentation(
            for: candidate13,
            currentVersion: current,
            now: t0.addingTimeInterval(23 * 3600),
            state: remindedState
        )
        XCTAssertTrue(duringCooldown.showStatusBadge)
        XCTAssertTrue(duringCooldown.showDockBadge)
        XCTAssertTrue(duringCooldown.showAboutBadge)
        XCTAssertFalse(duringCooldown.shouldShowPromptWindow)

        let afterCooldown = UpdateReminderPolicy.presentation(
            for: candidate13,
            currentVersion: current,
            now: t0.addingTimeInterval(24 * 3600),
            state: remindedState
        )
        XCTAssertTrue(afterCooldown.shouldShowPromptWindow)

        // 3. "Skip this version" clears all badges and prompt window.
        let skippedState = UpdateReminderPolicy.recordingSkipVersion(state: remindedState, version: candidate13.version)
        let skippedPres = UpdateReminderPolicy.presentation(
            for: candidate13,
            currentVersion: current,
            now: t0.addingTimeInterval(25 * 3600),
            state: skippedState
        )
        XCTAssertNil(skippedPres.availableCandidate)
        XCTAssertFalse(skippedPres.showStatusBadge)
        XCTAssertFalse(skippedPres.showDockBadge)
        XCTAssertFalse(skippedPres.showAboutBadge)
        XCTAssertFalse(skippedPres.shouldShowPromptWindow)
        XCTAssertEqual(skippedPres.skippedVersion, candidate13.version)

        // 4. Strictly higher version breaks skip.
        let higherPres = UpdateReminderPolicy.presentation(
            for: candidate14,
            currentVersion: current,
            now: t0.addingTimeInterval(25 * 3600),
            state: skippedState
        )
        XCTAssertEqual(higherPres.availableCandidate, candidate14)
        XCTAssertTrue(higherPres.showStatusBadge)
        XCTAssertTrue(higherPres.showDockBadge)
        XCTAssertTrue(higherPres.showAboutBadge)
        XCTAssertTrue(higherPres.shouldShowPromptWindow)

        // 5. Restoring skipped version restores badges immediately.
        let restoredState = UpdateReminderPolicy.clearingSkippedVersion(state: skippedState)
        let restoredPres = UpdateReminderPolicy.presentation(for: candidate13, currentVersion: current, now: t0, state: restoredState)
        XCTAssertNil(restoredPres.skippedVersion)
        XCTAssertTrue(restoredPres.showStatusBadge)
        XCTAssertTrue(restoredPres.showDockBadge)
        XCTAssertTrue(restoredPres.showAboutBadge)
    }

    func testReconciledStateClearsStaleCacheSkipAndETagAfterUpgrade() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let candidate13 = makeCandidate(version: "0.3.13")
        var state = UpdateReminderPolicy.recordingBackgroundSuccess(
            state: .empty,
            outcome: .available(candidate13),
            etag: "\"etag-13\"",
            currentVersion: SemanticVersion(major: 0, minor: 3, patch: 12),
            now: t0
        )
        state = UpdateReminderPolicy.recordingSkipVersion(state: state, version: candidate13.version)
        state.lastRemindedVersion = candidate13.version
        state.lastRemindedAt = t0

        // Still on 0.3.12 -> kept.
        let sameVersion = UpdateReminderPolicy.reconciledState(
            forCurrentVersion: SemanticVersion(major: 0, minor: 3, patch: 12),
            state: state
        )
        XCTAssertEqual(sameVersion.cachedCandidate, candidate13)
        XCTAssertEqual(sameVersion.skippedVersion, candidate13.version)

        // Upgraded to 0.3.13 (or 0.3.14) -> stale candidate, skip, remind-later and ETag are cleared.
        let upgraded = UpdateReminderPolicy.reconciledState(
            forCurrentVersion: SemanticVersion(major: 0, minor: 3, patch: 13),
            state: state
        )
        XCTAssertNil(upgraded.cachedCandidate)
        XCTAssertNil(upgraded.skippedVersion)
        XCTAssertNil(upgraded.lastRemindedVersion)
        XCTAssertNil(upgraded.lastRemindedAt)
        XCTAssertNil(upgraded.etag)

        let pres = UpdateReminderPolicy.presentation(
            for: candidate13,
            currentVersion: SemanticVersion(major: 0, minor: 3, patch: 13),
            now: t0,
            state: state
        )
        XCTAssertEqual(pres, .none)
    }

    func testETagAnd304DecisionPreservesCachedCandidateAcrossRestarts() {
        let current = SemanticVersion(major: 0, minor: 3, patch: 12)
        let candidate13 = makeCandidate(version: "0.3.13")
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(24 * 3600)

        let after200 = UpdateReminderPolicy.recordingBackgroundSuccess(
            state: .empty,
            outcome: .available(candidate13),
            etag: "\"v13-etag\"",
            currentVersion: current,
            now: t0
        )
        XCTAssertEqual(after200.etag, "\"v13-etag\"")
        XCTAssertEqual(after200.cachedCandidate, candidate13)

        // 304 Not Modified updates lastCheckedAt and preserves cachedCandidate and ETag.
        let after304 = UpdateReminderPolicy.recordingBackgroundNotModified(
            state: after200,
            etag: nil,
            currentVersion: current,
            now: t1
        )
        XCTAssertEqual(after304.lastCheckedAt, t1)
        XCTAssertEqual(after304.etag, "\"v13-etag\"")
        XCTAssertEqual(after304.cachedCandidate, candidate13)

        let pres = UpdateReminderPolicy.presentation(
            for: after304.cachedCandidate,
            currentVersion: current,
            now: t1,
            state: after304
        )
        XCTAssertEqual(pres.availableCandidate, candidate13)
        XCTAssertTrue(pres.showStatusBadge)
        XCTAssertTrue(pres.showDockBadge)
    }

    func testStoreRoundTripMissingFileAndCorruptFileTolerance() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ring-update-reminder-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = UpdateReminderStore(directory: dir)
        XCTAssertEqual(try store.load(), .empty)

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var saved = UpdateReminderState(
            settings: UpdateReminderSettings(
                autoCheckEnabled: false,
                checkIntervalSeconds: 43_200,
                failureBackoffSeconds: 1_800,
                remindLaterCooldownSeconds: 86_400
            ),
            lastCheckedAt: t0,
            lastFailedAt: nil,
            etag: "\"abc-123\"",
            cachedCandidate: makeCandidate(version: "0.3.13"),
            skippedVersion: SemanticVersion(major: 0, minor: 3, patch: 13),
            lastRemindedVersion: SemanticVersion(major: 0, minor: 3, patch: 14),
            lastRemindedAt: t0.addingTimeInterval(600)
        )
        try store.save(saved)
        let loaded = try store.load()
        XCTAssertEqual(loaded, saved)

        // Partial JSON falls back to safe defaults for missing keys.
        let partialJSON = """
        {
          "settings": { "autoCheckEnabled": false },
          "skippedVersion": "0.3.15"
        }
        """.data(using: .utf8)!
        try partialJSON.write(to: store.fileURL, options: .atomic)
        let partialLoaded = try store.load()
        XCTAssertFalse(partialLoaded.settings.autoCheckEnabled)
        XCTAssertEqual(partialLoaded.settings.checkIntervalSeconds, UpdateReminderSettings.defaultCheckIntervalSeconds)
        XCTAssertEqual(partialLoaded.skippedVersion, SemanticVersion(major: 0, minor: 3, patch: 15))

        // Corrupt JSON throws explicit decoding error instead of silently clobbering.
        try "{ not valid json".data(using: .utf8)!.write(to: store.fileURL, options: .atomic)
        XCTAssertThrowsError(try store.load()) { error in
            guard case UpdateReminderStoreError.decoding = error else {
                return XCTFail("Expected UpdateReminderStoreError.decoding, got \(error)")
            }
        }

        // Invalid SemanticVersion inside JSON is also rejected cleanly.
        saved.skippedVersion = nil
        try "{\"skippedVersion\":\"not-a-version\"}".data(using: .utf8)!.write(to: store.fileURL, options: .atomic)
        XCTAssertThrowsError(try store.load())
    }

    func testExtractChineseReleaseSummaryHandlesBilingualFallbackAndEmptyBodies() {
        let bilingual = """
        ## 新增与改进

        - 修复设置同步问题。
        - 加强并发与构建校验。

        ## What's New & Improved

        - Fixed settings sync.
        - Hardened concurrency and build checks.

        ---

        下载与安装：请查看说明。
        """
        XCTAssertEqual(
            UpdateReminderPolicy.extractChineseReleaseSummary(from: bilingual),
            "- 修复设置同步问题。\n- 加强并发与构建校验。"
        )

        let englishOnly = """
        - First improvement
        - Second improvement
        - Third improvement

        ---
        Footer line
        """
        XCTAssertEqual(
            UpdateReminderPolicy.extractChineseReleaseSummary(from: englishOnly, maxFallbackLines: 2),
            "- First improvement\n- Second improvement"
        )

        XCTAssertEqual(UpdateReminderPolicy.extractChineseReleaseSummary(from: "   \n\t\n "), "")
    }

    func testBadgedStatusItemIconRendersRedDotWhileUnbadgedRemainsTemplate() throws {
        let unbadged = StatusItemIcon.makeImage(hasBadge: false)
        XCTAssertTrue(unbadged.isTemplate)
        XCTAssertEqual(unbadged.accessibilityDescription, "Ring")

        let badged = StatusItemIcon.makeImage(hasBadge: true)
        XCTAssertFalse(badged.isTemplate)
        XCTAssertTrue(badged.isValid)
        XCTAssertGreaterThanOrEqual(badged.size.width, StatusItemIcon.fallbackCanvasSize.width)
        XCTAssertGreaterThanOrEqual(badged.size.height, StatusItemIcon.fallbackCanvasSize.height)

        var proposed = NSRect(origin: .zero, size: badged.size)
        let cgImage = try XCTUnwrap(badged.cgImage(forProposedRect: &proposed, context: nil, hints: nil))
        let width = cgImage.width
        let height = cgImage.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Top-right quadrant in CG bitmap coordinates (y=0 is top in memory buffer after CGContext.draw? check top half)
        var redDotPixels = 0
        for y in 0..<height {
            for x in (width / 2)..<width {
                let offset = (y * width + x) * 4
                let r = pixels[offset]
                let g = pixels[offset + 1]
                let b = pixels[offset + 2]
                let a = pixels[offset + 3]
                if a > 180 && r > 180 && g < 100 && b < 100 {
                    redDotPixels += 1
                }
            }
        }
        XCTAssertGreaterThan(redDotPixels, 5, "右上角必须真实绘制清晰红色更新提示点")
    }

    func testWindowCloseRemindLaterPolicySkipsDuringDownloadOrInstall() {
        XCTAssertTrue(UpdateReminderPolicy.shouldRecordRemindLaterOnWindowClose(
            isProgrammaticClose: false,
            isActivelyUpdating: false
        ))
        XCTAssertFalse(UpdateReminderPolicy.shouldRecordRemindLaterOnWindowClose(
            isProgrammaticClose: false,
            isActivelyUpdating: true
        ))
        XCTAssertFalse(UpdateReminderPolicy.shouldRecordRemindLaterOnWindowClose(
            isProgrammaticClose: true,
            isActivelyUpdating: false
        ))
        XCTAssertFalse(UpdateReminderPolicy.shouldRecordRemindLaterOnWindowClose(
            isProgrammaticClose: true,
            isActivelyUpdating: true
        ))
    }
}
