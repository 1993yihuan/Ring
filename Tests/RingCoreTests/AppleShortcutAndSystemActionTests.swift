import Foundation
import Testing
@testable import RingCore

struct AppleShortcutAndSystemActionTests {

    // MARK: - 1. Configuration Codable, Legacy Compatibility & Validation

    @Test
    func legacySystemActionAndNewActionsRoundTripWithoutBreakingSchemaV1() throws {
        let legacyLockSlotID = UUID()
        let shortcutSlotID = UUID()
        let screenshotSlotID = UUID()
        let folderSlotID = UUID()

        let legacyJSON = """
        {
          "version": 1,
          "visibleSlotCount": 8,
          "slots": [
            {
              "id": "\(legacyLockSlotID.uuidString)",
              "action": {
                "type": "systemAction",
                "systemAction": "lockScreen"
              }
            },
            {
              "id": "\(UUID().uuidString)"
            },
            {
              "id": "\(UUID().uuidString)"
            },
            {
              "id": "\(UUID().uuidString)"
            },
            {
              "id": "\(UUID().uuidString)"
            },
            {
              "id": "\(UUID().uuidString)"
            },
            {
              "id": "\(UUID().uuidString)"
            },
            {
              "id": "\(UUID().uuidString)"
            }
          ]
        }
        """.data(using: .utf8)!

        let decodedLegacy = try LauncherConfiguration.decoded(from: legacyJSON)
        #expect(decodedLegacy.version == 1)
        #expect(decodedLegacy.slots[0].id == legacyLockSlotID)
        #expect(decodedLegacy.slots[0].action == .systemAction(.lockScreen))

        var slots = LauncherConfiguration.empty().slots
        let shortcutRef = ShortcutReference(shortcutName: "  截屏 OCR  ",
                                            shortcutIdentifier: " 11111111-2222-3333-4444-555555555555 ",
                                            displayName: "   ")
        #expect(shortcutRef.shortcutName == "截屏 OCR")
        #expect(shortcutRef.shortcutIdentifier == "11111111-2222-3333-4444-555555555555")
        #expect(shortcutRef.displayName == "截屏 OCR")

        let blankIDRef = ShortcutReference(shortcutName: "翻译剪贴板",
                                           shortcutIdentifier: "   ",
                                           displayName: "快速翻译")
        #expect(blankIDRef.shortcutIdentifier == nil)
        #expect(blankIDRef.displayName == "快速翻译")

        slots[0] = Slot(id: shortcutSlotID, action: .shortcut(shortcutRef))
        slots[1] = Slot(id: screenshotSlotID, action: .systemAction(.screenshotArea))
        slots[2] = Slot(id: folderSlotID,
                        action: .folder(SlotFolder(name: "自动化",
                                                   items: [
                                                       FolderItem(action: .shortcut(blankIDRef)),
                                                       FolderItem(action: .systemAction(.toggleAppearance)),
                                                       FolderItem(action: .systemAction(.toggleMute)),
                                                       FolderItem(action: .systemAction(.displaySleep)),
                                                       FolderItem(action: .systemAction(.sleep))
                                                   ])))

        let config = LauncherConfiguration(slots: slots)
        let encoded = try config.encoded()
        let decoded = try LauncherConfiguration.decoded(from: encoded)
        #expect(decoded == config)
        #expect(decoded.slots[0].displayName == "截屏 OCR")
        #expect(decoded.slots[1].displayName == "区域截图")
    }

    @Test
    func configurationValidationRejectsBlankShortcutFields() throws {
        let emptyNameConfig = LauncherConfiguration(slots: [
            Slot(action: .shortcut(ShortcutReference(shortcutName: "   ", displayName: "名称")))
        ])
        do {
            try emptyNameConfig.validate()
            Issue.record("Expected validation error for blank shortcutName")
        } catch let error as ConfigurationError {
            #expect(error == .invalidReference("快捷指令名称为空"))
        }

        let blankNameJSON = """
        {
          "version": 1,
          "slots": [
            {
              "id": "\(UUID().uuidString)",
              "action": {
                "type": "shortcut",
                "shortcut": {
                  "shortcutName": "   ",
                  "displayName": "Valid"
                }
              }
            }
          ]
        }
        """.data(using: .utf8)!
        do {
            _ = try LauncherConfiguration.decoded(from: blankNameJSON)
            Issue.record("Expected decoding/validation failure for blank shortcutName")
        } catch let error as ConfigurationError {
            #expect(error == .invalidReference("快捷指令名称为空"))
        }
    }

    @Test
    func systemActionMetadataAndPreLaunchResetFlagsAreConsistent() {
        #expect(SystemActionKind.allCases.count == 6)
        for kind in SystemActionKind.allCases {
            #expect(!kind.defaultDisplayName.isEmpty)
            #expect(!kind.subtitle.isEmpty)
        }
        #expect(SystemActionKind.lockScreen.requiresPreLaunchTriggerReset)
        #expect(SystemActionKind.displaySleep.requiresPreLaunchTriggerReset)
        #expect(SystemActionKind.sleep.requiresPreLaunchTriggerReset)
        #expect(!SystemActionKind.screenshotArea.requiresPreLaunchTriggerReset)
        #expect(!SystemActionKind.toggleAppearance.requiresPreLaunchTriggerReset)
        #expect(!SystemActionKind.toggleMute.requiresPreLaunchTriggerReset)
    }

    // MARK: - 2. AppleShortcutListParser, Filter & Draft

    @Test
    func parserHandlesParenthesesInNamesMissingUUIDsBlankLinesAndDedup() {
        let uuid1 = "49FE999B-7B1D-4BC3-B1F3-5717C606905C"
        let uuid2 = "F8E7D750-14C0-46E8-9863-031C59151AD6"
        let raw = """

          Foo (Bar) (\(uuid1))  \r
        纯名称指令
        Not a UUID (1234-5678)
        重复测试 (\(uuid2))
        重复测试 (\(uuid2))
        纯名称指令
          （空前缀测试） (\(uuid1))
        """

        let parsed = AppleShortcutListParser.parse(raw)
        #expect(parsed == [
            AppleShortcutCandidate(name: "Foo (Bar)", identifier: uuid1),
            AppleShortcutCandidate(name: "纯名称指令", identifier: nil),
            AppleShortcutCandidate(name: "Not a UUID (1234-5678)", identifier: nil),
            AppleShortcutCandidate(name: "重复测试", identifier: uuid2)
        ])

        let filteredCase = AppleShortcutFilter.filter(parsed, query: "bar")
        #expect(filteredCase == [AppleShortcutCandidate(name: "Foo (Bar)", identifier: uuid1)])

        let filteredDiacritic = AppleShortcutFilter.filter([
            AppleShortcutCandidate(name: "Café Timer", identifier: nil),
            AppleShortcutCandidate(name: "Focus", identifier: nil)
        ], query: "cafe")
        #expect(filteredDiacritic.map(\.name) == ["Café Timer"])

        #expect(AppleShortcutFilter.filter(parsed, query: "   ") == parsed)
    }

    @Test
    func shortcutDraftTracksCandidateSelectionCustomDisplayNameAndMissingDetection() {
        let candidateA = AppleShortcutCandidate(name: "截屏翻译", identifier: "AAAAAAAA-1111-2222-3333-444444444444")
        let candidateB = AppleShortcutCandidate(name: "开启专注", identifier: "BBBBBBBB-1111-2222-3333-444444444444")

        var draft = ShortcutDraft()
        #expect(!draft.isValid)
        #expect(draft.buildReference() == nil)

        draft.selectCandidate(candidateA)
        #expect(draft.isValid)
        #expect(draft.displayName == "截屏翻译")
        #expect(draft.matches(candidate: candidateA))
        #expect(!draft.isMissingFromInstalled([candidateA, candidateB]))

        // Before custom edit, selecting another candidate updates displayName automatically
        draft.selectCandidate(candidateB)
        #expect(draft.shortcutName == "开启专注")
        #expect(draft.displayName == "开启专注")

        // After custom edit, selecting another candidate preserves custom displayName
        draft.updateDisplayName("工作专注")
        draft.selectCandidate(candidateA)
        #expect(draft.shortcutName == "截屏翻译")
        #expect(draft.displayName == "工作专注")
        let built = draft.buildReference()
        #expect(built == ShortcutReference(shortcutName: "截屏翻译",
                                           shortcutIdentifier: candidateA.identifier,
                                           displayName: "工作专注"))

        // Clearing custom displayName falls back to shortcutName on build
        draft.updateDisplayName("   ")
        #expect(draft.effectiveDisplayName == "截屏翻译")
        #expect(draft.buildReference()?.displayName == "截屏翻译")

        // Missing detection when deleted from installed shortcuts
        #expect(draft.isMissingFromInstalled([candidateB]))
    }

    // MARK: - 3. FolderItemEditor & FolderIconCacheKey

    @Test
    func folderItemEditorSupportsInPlaceAndFullSixItemShortcutEditing() {
        let shortcutA = ShortcutReference(shortcutName: "日报生成",
                                          shortcutIdentifier: "11111111-AAAA-BBBB-CCCC-000000000001",
                                          displayName: "写日报")
        let shortcutB = ShortcutReference(shortcutName: "一键清理",
                                          shortcutIdentifier: "22222222-AAAA-BBBB-CCCC-000000000002",
                                          displayName: "清理桌面")
        let shortcutItem = FolderItem(action: .shortcut(shortcutA))
        var items: [FolderItem] = [
            FolderItem(action: .systemAction(.lockScreen)),
            FolderItem(action: .systemAction(.screenshotArea)),
            FolderItem(action: .systemAction(.toggleAppearance)),
            FolderItem(action: .systemAction(.toggleMute)),
            shortcutItem,
            FolderItem(action: .systemAction(.sleep))
        ]
        #expect(items.count == SlotFolder.maxItemCount)

        for index in [0, 1, 2, 3, 5] {
            #expect(!items[index].action.isEditableInFolder)
        }
        #expect(shortcutItem.action.isEditableInFolder)

        var editor = FolderItemEditorState()
        let startedNonEditable = editor.beginEditing(item: items[1])
        #expect(!startedNonEditable)
        let startedEditable = editor.beginEditing(item: shortcutItem)
        #expect(startedEditable)
        #expect(editor.editingItemID == shortcutItem.id)

        // Simulate drag reordering during edit
        FolderItemReorder.move(&items, from: 4, to: 1)
        let reconciled = editor.reconcile(with: items)
        #expect(!reconciled)

        if case .shortcut(let id, var draft) = editor.session {
            draft.selectCandidate(AppleShortcutCandidate(name: shortcutB.shortcutName,
                                                         identifier: shortcutB.shortcutIdentifier))
            draft.updateDisplayName("快速清理")
            editor.session = .shortcut(itemID: id, draft: draft)
        } else {
            Issue.record("Expected shortcut edit session")
        }

        let saveResult = editor.saveShortcutEdit(to: &items)
        #expect((try? saveResult.get()) != nil)
        #expect(!editor.isEditing)
        #expect(items[1].id == shortcutItem.id)
        #expect(items[1].action == .shortcut(ShortcutReference(shortcutName: "一键清理",
                                                               shortcutIdentifier: "22222222-AAAA-BBBB-CCCC-000000000002",
                                                               displayName: "快速清理")))
    }

    @Test
    func folderIconCacheKeyDistinguishesSystemActionsAndShortcutsWithoutCollisions() {
        let sysKeys = Set(SystemActionKind.allCases.map { FolderIconCacheKey.itemKey(for: .systemAction($0)) })
        #expect(sysKeys.count == SystemActionKind.allCases.count)

        let ref1 = ShortcutReference(shortcutName: "A:B", shortcutIdentifier: "id1", displayName: "C")
        let ref2 = ShortcutReference(shortcutName: "A", shortcutIdentifier: "id1", displayName: "B:C")
        let refRenamed = ShortcutReference(shortcutName: "A:B", shortcutIdentifier: "id1", displayName: "D")

        let k1 = FolderIconCacheKey.itemKey(for: .shortcut(ref1))
        let k2 = FolderIconCacheKey.itemKey(for: .shortcut(ref2))
        let kRenamed = FolderIconCacheKey.itemKey(for: .shortcut(refRenamed))
        #expect(k1 != k2)
        #expect(k1 != kRenamed)
    }

    // MARK: - 4. SlotActionDispatcher Mock Routing Across All Actions

    private final class MockDispatcherExecutors: AppLaunching, WebURLLaunching, FileLaunching, ScreenLocking, SystemActionExecuting, ShortcutLaunching {
        var lockPrivateCount = 0
        var lockFallbackCount = 0
        var executedSystemActions: [SystemActionKind] = []
        var launchedShortcuts: [ShortcutReference] = []
        var systemErrorByKind: [SystemActionKind: String] = [:]
        var shortcutError: String?

        func openApp(_ reference: AppReference, completion: @escaping (String?) -> Void) { completion(nil) }
        func openWebURL(_ reference: WebURLReference, completion: @escaping (String?) -> Void) { completion(nil) }
        func openFile(_ reference: FileReference, completion: @escaping (String?) -> Void) { completion(nil) }

        func lockWithPrivateFramework() -> Bool {
            lockPrivateCount += 1
            return true
        }

        func lockWithDisplaySleepFallback() -> String? {
            lockFallbackCount += 1
            return nil
        }

        func executeSystemAction(_ kind: SystemActionKind, completion: @escaping (String?) -> Void) {
            executedSystemActions.append(kind)
            completion(systemErrorByKind[kind])
        }

        func runShortcut(_ reference: ShortcutReference, completion: @escaping (String?) -> Void) {
            launchedShortcuts.append(reference)
            completion(shortcutError)
        }
    }

    @Test
    func dispatcherRoutesNewSystemActionsAndShortcutsThroughInjectableProtocols() {
        let mock = MockDispatcherExecutors()
        let dispatcher = SlotActionDispatcher(appLauncher: mock,
                                              webURLLauncher: mock,
                                              fileLauncher: mock,
                                              screenLocker: mock,
                                              systemActionExecutor: mock,
                                              shortcutLauncher: mock)

        var results: [String?] = []
        dispatcher.open(.systemAction(.lockScreen)) { results.append($0) }
        #expect(mock.lockPrivateCount == 1)
        #expect(mock.executedSystemActions.isEmpty)

        let nonLockKinds: [SystemActionKind] = [.screenshotArea, .toggleAppearance, .toggleMute, .displaySleep, .sleep]
        for kind in nonLockKinds {
            dispatcher.open(.systemAction(kind)) { results.append($0) }
        }
        #expect(mock.executedSystemActions == nonLockKinds)

        let shortcutRef = ShortcutReference(shortcutName: "测试指令", shortcutIdentifier: "UUID-1", displayName: "测试")
        dispatcher.open(leafAction: .shortcut(shortcutRef)) { results.append($0) }
        #expect(mock.launchedShortcuts == [shortcutRef])
        #expect(results == Array(repeating: nil, count: 7))

        mock.systemErrorByKind[.toggleMute] = SlotActionDispatchError.systemActionFailed(.toggleMute, "无设备").description
        var muteError: String?
        dispatcher.open(.systemAction(.toggleMute)) { muteError = $0 }
        #expect(muteError == "静音切换失败：无设备")

        mock.shortcutError = SlotActionDispatchError.shortcutNotFound("测试指令").description
        var shortcutErr: String?
        dispatcher.open(.shortcut(shortcutRef)) { shortcutErr = $0 }
        #expect(shortcutErr == "未找到快捷指令「测试指令」，可能已被删除或重命名。")
    }
}
