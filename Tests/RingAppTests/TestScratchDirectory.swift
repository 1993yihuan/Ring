import Foundation

/// Root of the checkout, derived from this test file rather than from the process,
/// so a bare test run writes inside the project too.
private func projectRootFromSourceFile() -> URL {
    URL(fileURLWithPath: #filePath)          // <root>/Tests/RingAppTests/TestScratchDirectory.swift
        .deletingLastPathComponent()          // <root>/Tests/RingAppTests
        .deletingLastPathComponent()          // <root>/Tests
        .deletingLastPathComponent()          // <root>
}

/// Test data must live inside the project (`RING_TEST_DATA_DIR` / `build/test-data`),
/// never in the system temporary directory. Mirrors `RingCoreTests.testScratchDirectory()`.
func testScratchDirectory() -> URL {
    let base: URL
    if let configured = ProcessInfo.processInfo.environment["RING_TEST_DATA_DIR"], !configured.isEmpty {
        base = URL(fileURLWithPath: configured, isDirectory: true)
    } else {
        base = projectRootFromSourceFile().appendingPathComponent("build/test-data", isDirectory: true)
    }
    do {
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    } catch {
        fatalError("Ring 测试数据目录不可用：\(base.path)（\(error)）。测试数据必须留在项目内，不回退系统临时目录。")
    }
    let directory = base.appendingPathComponent("RingTests-\(UUID().uuidString)", isDirectory: true)
    do {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
        fatalError("无法创建 Ring 测试数据子目录：\(directory.path)（\(error)）")
    }
    return directory
}
