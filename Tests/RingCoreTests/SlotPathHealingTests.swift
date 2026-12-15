import Foundation
import Testing
@testable import RingCore

struct SlotPathHealingTests {
    @Test
    func slotPathHealerUpdatesAllMatchingTargetsWhilePreservingDisplayNamesAndCustomIcons() {
        var config = LauncherConfiguration.empty(visibleSlotCount: 4)
        let originalApp = AppReference(
            bundleIdentifier: nil,
            displayName: "我的浏览器",
            path: "/Applications/OldBrowser.app",
            bookmarkData: Data("old-app".utf8)
        )
        let healedApp = AppReference(
            bundleIdentifier: "com.example.browser",
            displayName: "Browser",
            path: "/Applications/Tools/NewBrowser.app",
            bookmarkData: Data("new-app".utf8)
        )

        let originalFile = FileReference(
            path: "/tmp/old-notes.md",
            displayName: "会议纪要",
            isDirectory: false,
            bookmarkData: Data("old-file".utf8),
            customIcon: .symbol(name: "note.text", color: .amber)
        )
        let healedFile = FileReference(
            path: "/tmp/archive/renamed-notes.md",
            displayName: "renamed-notes.md",
            isDirectory: false,
            bookmarkData: Data("new-file".utf8),
            customIcon: nil
        )

        config.slots[0].action = .app(originalApp)
        config.slots[1].action = .webURL(WebURLReference(
            urlString: "https://example.com",
            displayName: "Portal",
            preferredBrowser: AppReference(
                bundleIdentifier: nil,
                displayName: "Browser",
                path: "/Applications/OldBrowser.app",
                bookmarkData: Data("old-app".utf8)
            )
        ))
        config.slots[2].action = .file(originalFile)
        config.slots[3].action = .folder(SlotFolder(
            name: "常用",
            items: [
                FolderItem(action: .file(FileReference(
                    path: "/tmp/old-notes.md",
                    displayName: "子项别名",
                    isDirectory: false,
                    bookmarkData: Data("old-file".utf8),
                    customIcon: .image(fileName: "child.png")
                ))),
                FolderItem(action: .webURL(WebURLReference(
                    urlString: "https://docs.example.com",
                    displayName: "Docs",
                    preferredBrowser: originalApp
                )))
            ]
        ))
        // Hidden trailing slot (> visibleSlotCount) must also be healed
        config.slots[7].action = .file(originalFile)

        let updated = SlotPathHealer.applying(
            [
                .app(original: originalApp, updated: healedApp),
                .file(original: originalFile, updated: healedFile)
            ],
            in: config
        )

        if case .app(let topApp)? = updated.slots[0].action {
            #expect(topApp.path == "/Applications/Tools/NewBrowser.app")
            #expect(topApp.bundleIdentifier == "com.example.browser")
            #expect(topApp.displayName == "我的浏览器")
            #expect(topApp.bookmarkData == Data("new-app".utf8))
        } else {
            Issue.record("Expected healed app in slot 0")
        }

        if case .webURL(let topWeb)? = updated.slots[1].action {
            #expect(topWeb.preferredBrowser?.path == "/Applications/Tools/NewBrowser.app")
            #expect(topWeb.preferredBrowser?.displayName == "Browser")
        } else {
            Issue.record("Expected healed preferredBrowser in slot 1")
        }

        if case .file(let topFile)? = updated.slots[2].action {
            #expect(topFile.path == "/tmp/archive/renamed-notes.md")
            #expect(topFile.displayName == "会议纪要")
            #expect(topFile.customIcon == .symbol(name: "note.text", color: .amber))
            #expect(topFile.bookmarkData == Data("new-file".utf8))
        } else {
            Issue.record("Expected healed file in slot 2")
        }

        if case .folder(let folder)? = updated.slots[3].action {
            if case .file(let childFile) = folder.items[0].action {
                #expect(childFile.path == "/tmp/archive/renamed-notes.md")
                #expect(childFile.displayName == "子项别名")
                #expect(childFile.customIcon == .image(fileName: "child.png"))
            } else {
                Issue.record("Expected healed file child item")
            }
            if case .webURL(let childWeb) = folder.items[1].action {
                #expect(childWeb.preferredBrowser?.path == "/Applications/Tools/NewBrowser.app")
            } else {
                Issue.record("Expected healed web child preferredBrowser")
            }
        } else {
            Issue.record("Expected folder in slot 3")
        }

        if case .file(let hiddenFile)? = updated.slots[7].action {
            #expect(hiddenFile.path == "/tmp/archive/renamed-notes.md")
            #expect(hiddenFile.displayName == "会议纪要")
        } else {
            Issue.record("Expected healed hidden slot 7")
        }
    }

    @Test
    func slotPathHealerDoesNotMatchDifferentBookmarkOrUnrelatedPath() {
        var config = LauncherConfiguration.empty()
        let refA = FileReference(path: "/tmp/a.txt", displayName: "A", isDirectory: false, bookmarkData: Data("bm-a".utf8))
        let refB = FileReference(path: "/tmp/a.txt", displayName: "B", isDirectory: false, bookmarkData: Data("bm-b".utf8))
        let healedA = FileReference(path: "/tmp/a-moved.txt", displayName: "a-moved.txt", isDirectory: false, bookmarkData: Data("bm-a2".utf8))

        config.slots[0].action = .file(refA)
        config.slots[1].action = .file(refB)

        let updated = SlotPathHealer.applying([.file(original: refA, updated: healedA)], in: config)
        if case .file(let first)? = updated.slots[0].action,
           case .file(let second)? = updated.slots[1].action {
            #expect(first.path == "/tmp/a-moved.txt")
            #expect(second.path == "/tmp/a.txt")
        } else {
            Issue.record("Expected file slots")
        }
    }
}
