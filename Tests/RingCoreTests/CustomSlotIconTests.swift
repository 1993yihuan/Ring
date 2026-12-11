import Foundation
import Testing
@testable import RingCore

struct CustomSlotIconTests {
    @Test
    func customSlotIconRoundTripsAcrossWebFileFolderAndChildren() throws {
        var config = LauncherConfiguration.empty(visibleSlotCount: 4)
        config.slots[0].action = .webURL(WebURLReference(
            urlString: "https://github.com",
            displayName: "GitHub 仓库",
            cachedIconFileName: "gh.png",
            customIcon: .symbol(name: "chevron.left.forwardslash.chevron.right", color: .indigo)
        ))
        config.slots[1].action = .file(FileReference(
            path: "/Users/dev/Projects",
            displayName: "项目目录",
            isDirectory: true,
            customIcon: .image(fileName: "11111111-1111-1111-1111-111111111111.png")
        ))
        config.slots[2].action = .folder(SlotFolder(
            name: "研发工具",
            items: [
                FolderItem(action: .file(FileReference(
                    path: "/Users/dev/notes.md",
                    displayName: "随手记",
                    isDirectory: false,
                    customIcon: .symbol(name: "note.text", color: .amber)
                ))),
                FolderItem(action: .webURL(WebURLReference(
                    urlString: "https://linear.app",
                    displayName: "任务板",
                    customIcon: .image(fileName: "22222222-2222-2222-2222-222222222222.png")
                )))
            ],
            customIcon: .symbol(name: "hammer.fill", color: .teal)
        ))

        let data = try config.encoded()
        let decoded = try LauncherConfiguration.decoded(from: data)
        #expect(decoded == config)
    }

    @Test
    func legacyConfigurationWithoutCustomIconDecodesLosslessly() throws {
        let legacyJSON = """
        {
          "version": 1,
          "visibleSlotCount": 3,
          "slots": [
            {
              "id": "\(UUID().uuidString)",
              "action": {
                "type": "webURL",
                "webURL": {
                  "urlString": "https://example.com",
                  "displayName": "Example",
                  "cachedIconFileName": "example.png"
                }
              }
            },
            {
              "id": "\(UUID().uuidString)",
              "action": {
                "type": "file",
                "file": {
                  "path": "/tmp/docs",
                  "displayName": "Docs",
                  "isDirectory": true
                }
              }
            },
            {
              "id": "\(UUID().uuidString)",
              "action": {
                "type": "folder",
                "folder": {
                  "id": "\(UUID().uuidString)",
                  "name": "常用",
                  "items": [
                    {
                      "id": "\(UUID().uuidString)",
                      "action": {
                        "type": "file",
                        "file": {
                          "path": "/tmp/a.txt",
                          "displayName": "a.txt",
                          "isDirectory": false
                        }
                      }
                    }
                  ]
                }
              }
            }
          ]
        }
        """.data(using: .utf8)!

        let decoded = try LauncherConfiguration.decoded(from: legacyJSON)
        if case .webURL(let web)? = decoded.slots[0].action {
            #expect(web.customIcon == nil)
            #expect(web.cachedIconFileName == "example.png")
        } else {
            Issue.record("Expected webURL in slot 0")
        }
        if case .file(let file)? = decoded.slots[1].action {
            #expect(file.customIcon == nil)
        } else {
            Issue.record("Expected file in slot 1")
        }
        if case .folder(let folder)? = decoded.slots[2].action {
            #expect(folder.customIcon == nil)
            if case .file(let childFile)? = folder.items.first?.action {
                #expect(childFile.customIcon == nil)
            } else {
                Issue.record("Expected file child item")
            }
        } else {
            Issue.record("Expected folder in slot 2")
        }
    }

    @Test
    func validationRejectsEmptySymbolsAndUnsafeImageFileNames() {
        let invalidIcons: [CustomSlotIcon] = [
            .symbol(name: "", color: .blue),
            .symbol(name: "   \n  ", color: .green),
            .image(fileName: ""),
            .image(fileName: ".png"),
            .image(fileName: "icon.jpg"),
            .image(fileName: "sub/icon.png"),
            .image(fileName: "sub\\icon.png"),
            .image(fileName: "../secret.png"),
            .image(fileName: " icon.png ")
        ]

        for badIcon in invalidIcons {
            var webConfig = LauncherConfiguration.empty()
            webConfig.slots[0].action = .webURL(WebURLReference(
                urlString: "https://example.com",
                displayName: "Example",
                customIcon: badIcon
            ))
            #expect(throws: ConfigurationError.self) {
                try webConfig.validate()
            }

            var fileConfig = LauncherConfiguration.empty()
            fileConfig.slots[0].action = .file(FileReference(
                path: "/tmp/file",
                displayName: "File",
                isDirectory: false,
                customIcon: badIcon
            ))
            #expect(throws: ConfigurationError.self) {
                try fileConfig.validate()
            }

            var folderConfig = LauncherConfiguration.empty()
            folderConfig.slots[0].action = .folder(SlotFolder(
                name: "Folder",
                items: [],
                customIcon: badIcon
            ))
            #expect(throws: ConfigurationError.self) {
                try folderConfig.validate()
            }

            var childConfig = LauncherConfiguration.empty()
            childConfig.slots[0].action = .folder(SlotFolder(
                name: "Folder",
                items: [
                    FolderItem(action: .file(FileReference(
                        path: "/tmp/a",
                        displayName: "A",
                        isDirectory: false,
                        customIcon: badIcon
                    )))
                ]
            ))
            #expect(throws: ConfigurationError.self) {
                try childConfig.validate()
            }
        }
    }

    @Test
    func webURLFormStateAndFolderEditorPreserveCustomIconAndRefreshKeys() {
        let initialWeb = WebURLReference(
            urlString: "https://github.com",
            displayName: "GitHub",
            cachedIconFileName: "gh.png",
            customIcon: .symbol(name: "star.fill", color: .amber)
        )
        var draft = WebURLDraft(initialReference: initialWeb)
        #expect(draft.form.customIcon == .symbol(name: "star.fill", color: .amber))

        _ = draft.form.updateURLInput("linear.app")
        draft.form.updateDisplayName("Linear")
        #expect(draft.form.customIcon == .symbol(name: "star.fill", color: .amber))
        let built = draft.buildReference(installedBrowsers: [])
        #expect(built?.customIcon == .symbol(name: "star.fill", color: .amber))
        #expect(built?.displayName == "Linear")

        draft.reset()
        #expect(draft.form.customIcon == nil)

        // Folder file item editor preserves customIcon across displayName edits and drops it when converting to app
        let fileItem = FolderItem(action: .file(FileReference(
            path: "/tmp/work",
            displayName: "Work",
            isDirectory: true,
            customIcon: .symbol(name: "briefcase.fill", color: .blue)
        )))
        var items = [fileItem]
        var editor = FolderItemEditorState()
        let startedFile = editor.beginEditing(item: fileItem)
        #expect(startedFile)
        editor.updateFileDisplayName("工作区")
        editor.updateFileCustomIcon(.image(fileName: "work.png"))
        let saved = editor.saveFileEdit(to: &items)
        #expect((try? saved.get()) != nil)
        if case .file(let updated) = items[0].action {
            #expect(updated.displayName == "工作区")
            #expect(updated.customIcon == .image(fileName: "work.png"))
        } else {
            Issue.record("Expected updated file item")
        }

        // FolderIconCacheKey changes when child customIcon changes
        let defaultChild = FileReference(path: "/tmp/work", displayName: "工作区", isDirectory: true, customIcon: nil)
        let customChild = FileReference(path: "/tmp/work", displayName: "工作区", isDirectory: true, customIcon: .image(fileName: "work.png"))
        #expect(FolderIconCacheKey.itemKey(for: .file(defaultChild)) != FolderIconCacheKey.itemKey(for: .file(customChild)))

        // Converting file item to .app discards file customIcon cleanly
        let startedConvert = editor.beginEditing(item: items[0])
        #expect(startedConvert)
        editor.applyFilePickerResult(.app(AppReference(
            bundleIdentifier: "com.apple.Safari",
            displayName: "Safari",
            path: "/Applications/Safari.app"
        )))
        let converted = editor.saveFileEdit(to: &items)
        #expect((try? converted.get()) != nil)
        if case .app = items[0].action {
            // Expected conversion
        } else {
            Issue.record("Expected conversion to .app")
        }
    }

    @Test
    func slotIconCacheChangePolicyDetectsCustomIconAndDisplayNameChanges() {
        var base = LauncherConfiguration.empty(visibleSlotCount: 4)
        base.slots[0].action = .file(FileReference(path: "/tmp/a", displayName: "Alpha", isDirectory: true))
        base.slots[1].action = .folder(SlotFolder(name: "Docs", items: []))

        var nextIconChanged = base
        nextIconChanged.slots[0].action = .file(FileReference(
            path: "/tmp/a",
            displayName: "Alpha",
            isDirectory: true,
            customIcon: .symbol(name: "folder.fill", color: .purple)
        ))
        let iconPlan = SlotIconCacheChangePolicy.plan(previous: base, next: nextIconChanged)
        #expect(iconPlan.slotsToPrewarm.map(\.id) == [base.slots[0].id])

        var nextNameChanged = base
        nextNameChanged.slots[1].action = .folder(SlotFolder(name: "重要文档", items: []))
        let namePlan = SlotIconCacheChangePolicy.plan(previous: base, next: nextNameChanged)
        #expect(namePlan.slotsToPrewarm.map(\.id) == [base.slots[1].id])
    }

    @Test
    func customIconCacheCleanupPolicyProtectsHiddenSlotsFoldersAndGracePeriod() {
        var config = LauncherConfiguration.empty(visibleSlotCount: 3)
        config.slots[0].action = .file(FileReference(
            path: "/tmp/a",
            displayName: "A",
            isDirectory: true,
            customIcon: .image(fileName: "visible-file.png")
        ))
        config.slots[1].action = .folder(SlotFolder(
            name: "Tools",
            items: [
                FolderItem(action: .webURL(WebURLReference(
                    urlString: "https://a.example",
                    displayName: "A",
                    customIcon: .image(fileName: "child-web.png")
                ))),
                FolderItem(action: .file(FileReference(
                    path: "/tmp/b",
                    displayName: "B",
                    isDirectory: false,
                    customIcon: .symbol(name: "doc.text.fill", color: .blue)
                )))
            ],
            customIcon: .image(fileName: "folder-icon.png")
        ))
        // Hidden trailing slot (> visibleSlotCount) must remain protected
        config.slots[6].action = .webURL(WebURLReference(
            urlString: "https://hidden.example",
            displayName: "Hidden",
            customIcon: .image(fileName: "hidden-tail.png")
        ))

        let referenced = CustomIconCacheCleanupPolicy.referencedFileNames(in: config)
        #expect(referenced == ["visible-file.png", "child-web.png", "folder-icon.png", "hidden-tail.png"])

        let now = Date(timeIntervalSince1970: 20_000)
        let files: [(fileName: String, modifiedAt: Date?)] = [
            ("visible-file.png", now.addingTimeInterval(-3600)),
            ("child-web.png", now.addingTimeInterval(-3600)),
            ("folder-icon.png", now.addingTimeInterval(-3600)),
            ("hidden-tail.png", now.addingTimeInterval(-3600)),
            ("fresh-draft.png", now.addingTimeInterval(-15)),
            ("old-orphan.png", now.addingTimeInterval(-120)),
            (".DS_Store", now.addingTimeInterval(-3600))
        ]
        let pruned = CustomIconCacheCleanupPolicy.orphanedFileNames(
            existingFiles: files,
            referencedFileNames: referenced,
            now: now,
            gracePeriodSeconds: 60
        )
        #expect(pruned == ["old-orphan.png"])
    }

    @Test
    func shortcutCustomIconRoundTripsAndLegacyWithoutCustomIconDecodesLosslessly() throws {
        var config = LauncherConfiguration.empty(visibleSlotCount: 4)
        config.slots[0].action = .shortcut(ShortcutReference(
            shortcutName: "日报生成",
            shortcutIdentifier: "11111111-1111-1111-1111-111111111111",
            displayName: "每日汇总",
            customIcon: .symbol(name: "bolt.fill", color: .orange)
        ))
        config.slots[1].action = .folder(SlotFolder(
            name: "效率",
            items: [
                FolderItem(action: .shortcut(ShortcutReference(
                    shortcutName: "截屏 OCR",
                    shortcutIdentifier: nil,
                    displayName: "OCR",
                    customIcon: .image(fileName: "shortcut-ocr.png")
                )))
            ]
        ))

        let data = try config.encoded()
        let decoded = try LauncherConfiguration.decoded(from: data)
        #expect(decoded == config)

        let legacyJSON = """
        {
          "version": 1,
          "visibleSlotCount": 3,
          "slots": [
            {
              "id": "\(UUID().uuidString)",
              "action": {
                "type": "shortcut",
                "shortcut": {
                  "shortcutName": "Legacy Shortcut",
                  "shortcutIdentifier": "22222222-2222-2222-2222-222222222222",
                  "displayName": "Legacy"
                }
              }
            }
          ]
        }
        """.data(using: .utf8)!
        let legacyDecoded = try LauncherConfiguration.decoded(from: legacyJSON)
        if case .shortcut(let ref)? = legacyDecoded.slots[0].action {
            #expect(ref.shortcutName == "Legacy Shortcut")
            #expect(ref.displayName == "Legacy")
            #expect(ref.customIcon == nil)
        } else {
            Issue.record("Expected legacy shortcut in slot 0")
        }
    }

    @Test
    func shortcutCustomIconValidationDraftCacheKeyAndCleanupWorkEndToEnd() {
        var invalidTopConfig = LauncherConfiguration.empty()
        invalidTopConfig.slots[0].action = .shortcut(ShortcutReference(
            shortcutName: "Bad",
            customIcon: .image(fileName: "../escape.png")
        ))
        #expect(throws: ConfigurationError.self) {
            try invalidTopConfig.validate()
        }

        var invalidChildConfig = LauncherConfiguration.empty()
        invalidChildConfig.slots[0].action = .folder(SlotFolder(
            name: "Folder",
            items: [
                FolderItem(action: .shortcut(ShortcutReference(
                    shortcutName: "Bad Child",
                    customIcon: .symbol(name: "   ", color: .blue)
                )))
            ]
        ))
        #expect(throws: ConfigurationError.self) {
            try invalidChildConfig.validate()
        }

        let initial = ShortcutReference(
            shortcutName: "A",
            shortcutIdentifier: "id-a",
            displayName: "自定义A",
            customIcon: .symbol(name: "sparkles", color: .purple)
        )
        var draft = ShortcutDraft(initialReference: initial)
        #expect(draft.customIcon == .symbol(name: "sparkles", color: .purple))
        draft.selectCandidate(AppleShortcutCandidate(name: "B", identifier: "id-b"))
        #expect(draft.customIcon == .symbol(name: "sparkles", color: .purple))
        let built = draft.buildReference()
        #expect(built?.shortcutName == "B")
        #expect(built?.customIcon == .symbol(name: "sparkles", color: .purple))
        draft.reset()
        #expect(draft.customIcon == nil)

        var folderItems = [FolderItem(action: .shortcut(initial))]
        var editor = FolderItemEditorState()
        let startedShortcutEdit = editor.beginEditing(item: folderItems[0])
        #expect(startedShortcutEdit)
        if case .shortcut(let itemID, var editDraft) = editor.session {
            editDraft.customIcon = .image(fileName: "folder-sc.png")
            editor.session = .shortcut(itemID: itemID, draft: editDraft)
        } else {
            Issue.record("Expected shortcut edit session")
        }
        #expect((try? editor.saveShortcutEdit(to: &folderItems).get()) != nil)
        if case .shortcut(let savedShortcut) = folderItems[0].action {
            #expect(savedShortcut.customIcon == .image(fileName: "folder-sc.png"))
        } else {
            Issue.record("Expected saved shortcut item")
        }

        let defaultShortcut = ShortcutReference(shortcutName: "A", shortcutIdentifier: "id-a", displayName: "A")
        let symbolShortcut = ShortcutReference(
            shortcutName: "A",
            shortcutIdentifier: "id-a",
            displayName: "A",
            customIcon: .symbol(name: "bolt.fill", color: .blue)
        )
        let imageShortcut = ShortcutReference(
            shortcutName: "A",
            shortcutIdentifier: "id-a",
            displayName: "A",
            customIcon: .image(fileName: "sc.png")
        )
        let kDefault = FolderIconCacheKey.itemKey(for: .shortcut(defaultShortcut))
        let kSymbol = FolderIconCacheKey.itemKey(for: .shortcut(symbolShortcut))
        let kImage = FolderIconCacheKey.itemKey(for: .shortcut(imageShortcut))
        #expect(kDefault != kSymbol)
        #expect(kDefault != kImage)
        #expect(kSymbol != kImage)

        var cleanupConfig = LauncherConfiguration.empty(visibleSlotCount: 3)
        cleanupConfig.slots[0].action = .shortcut(ShortcutReference(
            shortcutName: "Top",
            customIcon: .image(fileName: "top-shortcut.png")
        ))
        cleanupConfig.slots[1].action = .folder(SlotFolder(
            name: "Folder",
            items: [
                FolderItem(action: .shortcut(ShortcutReference(
                    shortcutName: "Child",
                    customIcon: .image(fileName: "child-shortcut.png")
                )))
            ]
        ))
        cleanupConfig.slots[7].action = .shortcut(ShortcutReference(
            shortcutName: "Hidden",
            customIcon: .image(fileName: "hidden-shortcut.png")
        ))
        let referenced = CustomIconCacheCleanupPolicy.referencedFileNames(in: cleanupConfig)
        #expect(referenced == ["top-shortcut.png", "child-shortcut.png", "hidden-shortcut.png"])
    }
}
