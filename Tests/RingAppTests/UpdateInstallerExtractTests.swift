import Foundation
import XCTest
@testable import RingApp
@testable import RingCore

final class UpdateInstallerExtractTests: XCTestCase {
    private func projectRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func makeSignedStubApp(at appURL: URL, root: URL) throws {
        let fm = FileManager.default
        let macOSDir = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resourcesDir = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: resourcesDir, withIntermediateDirectories: true)

        try fm.copyItem(
            at: root.appendingPathComponent("Packaging/Info.plist"),
            to: appURL.appendingPathComponent("Contents/Info.plist")
        )
        try fm.copyItem(
            at: root.appendingPathComponent("LICENSE"),
            to: resourcesDir.appendingPathComponent("LICENSE")
        )

        // Minimal shell script executable is insufficient for codesign --verify --strict;
        // compile a tiny Mach-O binary so codesign and lipo see a real ad-hoc signed bundle.
        let stubSource = appURL.deletingLastPathComponent().appendingPathComponent("stub.c")
        try "int main(void) { return 0; }\n".write(to: stubSource, atomically: true, encoding: .utf8)
        let executable = macOSDir.appendingPathComponent("Ring")
        let cc = UpdateInstaller.run("/usr/bin/clang", [stubSource.path, "-o", executable.path])
        XCTAssertEqual(cc.status, 0, "clang failed: \(cc.output)")
        try? fm.removeItem(at: stubSource)

        let sign = UpdateInstaller.run("/usr/bin/codesign", ["--force", "--sign", "-", "--timestamp=none", appURL.path])
        XCTAssertEqual(sign.status, 0, "codesign failed: \(sign.output)")
    }

    func testExtractSucceedsWithDragDropLayoutAndIgnoresSymlinkAndHiddenFiles() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let root = projectRoot()
        let fm = FileManager.default
        let stage = scratch.appendingPathComponent("stage", isDirectory: true)
        let app = stage.appendingPathComponent("Ring.app", isDirectory: true)
        try makeSignedStubApp(at: app, root: root)

        // Include the exact Finder drag-and-drop layout items produced by package-dmg.sh.
        try fm.createSymbolicLink(atPath: stage.appendingPathComponent("Applications").path,
                                  withDestinationPath: "/Applications")
        let bgDir = stage.appendingPathComponent(".background", isDirectory: true)
        try fm.createDirectory(at: bgDir, withIntermediateDirectories: true)
        try Data([0x4D, 0x4D, 0x00, 0x2A]).write(to: bgDir.appendingPathComponent("background.tiff"))

        let dmgRW = scratch.appendingPathComponent("ring-rw.dmg")
        let createRW = UpdateInstaller.run("/usr/bin/hdiutil", [
            "create", "-volname", "Ring", "-srcfolder", stage.path, "-ov", "-fs", "HFS+", "-format", "UDRW", dmgRW.path
        ])
        XCTAssertEqual(createRW.status, 0, createRW.output)

        let rwMount = scratch.appendingPathComponent("rw-mount", isDirectory: true)
        try fm.createDirectory(at: rwMount, withIntermediateDirectories: true)
        let attachRW = UpdateInstaller.run("/usr/bin/hdiutil", [
            "attach", "-nobrowse", "-noautoopen", "-noverify", "-readwrite", "-mountpoint", rwMount.path, dmgRW.path
        ])
        XCTAssertEqual(attachRW.status, 0, attachRW.output)

        let hide = UpdateInstaller.run("/usr/bin/chflags", ["hidden", rwMount.appendingPathComponent(".background").path])
        XCTAssertEqual(hide.status, 0, hide.output)
        let dsWrite = UpdateInstaller.run("/usr/bin/python3", [
            root.appendingPathComponent("scripts/lib/dmg-dsstore.py").path,
            "write", rwMount.path, "Ring", ".background/background.tiff"
        ])
        XCTAssertEqual(dsWrite.status, 0, dsWrite.output)
        let detachRW = UpdateInstaller.run("/usr/bin/hdiutil", ["detach", rwMount.path])
        XCTAssertEqual(detachRW.status, 0, detachRW.output)

        let dmgFinal = scratch.appendingPathComponent("Ring-test.dmg")
        let convert = UpdateInstaller.run("/usr/bin/hdiutil", [
            "convert", dmgRW.path, "-format", "UDZO", "-o", dmgFinal.path
        ])
        XCTAssertEqual(convert.status, 0, convert.output)

        let staging = scratch.appendingPathComponent("extract-staging", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let result = UpdateInstaller.extract(dmg: dmgFinal, into: staging)

        switch result {
        case .failure(let error):
            XCTFail("Expected extract to succeed with drag-and-drop DMG layout, got: \(error)")
        case .success(let prepared):
            XCTAssertEqual(prepared.app.lastPathComponent, "Ring.app")
            XCTAssertEqual(prepared.facts.bundleIdentifier, UpdatePolicy.expectedBundleIdentifier)
            XCTAssertTrue(prepared.facts.hasMainExecutable)
            XCTAssertTrue(prepared.facts.hasLicense)
            XCTAssertTrue(prepared.facts.signatureValid)
            XCTAssertFalse(fm.fileExists(atPath: staging.appendingPathComponent("Applications").path))
            XCTAssertFalse(fm.fileExists(atPath: staging.appendingPathComponent(".background").path))
            XCTAssertFalse(fm.fileExists(atPath: staging.appendingPathComponent(".DS_Store").path))
        }
    }

    func testExtractRejectsDMGWithMultipleVisibleAppBundles() throws {
        let scratch = testScratchDirectory()
        defer { try? FileManager.default.removeItem(at: scratch) }

        let root = projectRoot()
        let fm = FileManager.default
        let stage = scratch.appendingPathComponent("stage-multi", isDirectory: true)
        try makeSignedStubApp(at: stage.appendingPathComponent("Ring.app", isDirectory: true), root: root)
        try makeSignedStubApp(at: stage.appendingPathComponent("Extra.app", isDirectory: true), root: root)

        let dmg = scratch.appendingPathComponent("Ring-multi.dmg")
        let create = UpdateInstaller.run("/usr/bin/hdiutil", [
            "create", "-volname", "Ring", "-srcfolder", stage.path, "-ov", "-format", "UDZO", dmg.path
        ])
        XCTAssertEqual(create.status, 0, create.output)

        let staging = scratch.appendingPathComponent("extract-multi", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let result = UpdateInstaller.extract(dmg: dmg, into: staging)

        guard case .failure(.invalidPackage) = result else {
            return XCTFail("Expected .invalidPackage when DMG has 2 visible .app bundles, got: \(result)")
        }
    }
}
