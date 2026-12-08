import Foundation
import Testing
@testable import RingCore

struct FolderItemEditorTests {
    private let safari = AppReference(bundleIdentifier: "com.apple.Safari",
                                      displayName: "Safari",
                                      path: "/Applications/Safari.app")
    private let chrome = AppReference(bundleIdentifier: "com.google.Chrome",
                                      displayName: "Google Chrome",
                                      path: "/Applications/Google Chrome.app")
    private let missingBrowser = AppReference(bundleIdentifier: "com.example.MissingBrowser",
                                              displayName: "Arc",
                                              path: "/Applications/Arc.app")
    private let textEdit = AppReference(bundleIdentifier: "com.apple.TextEdit",
                                        displayName: "TextEdit",
                                        path: "/System/Applications/TextEdit.app")

    @Test
    func inPlaceEditPreservesIDAndOrderForWebAndFileItems() {
        let appItem = FolderItem(action: .app(safari))
        let webItem = FolderItem(action: .webURL(WebURLReference(urlString: "https://github.com",
                                                                 displayName: "GitHub",
                                                                 preferredBrowser: safari,
                                                                 cachedIconFileName: "gh.png")))
        let fileItem = FolderItem(action: .file(FileReference(path: "/tmp/notes.txt",
                                                              displayName: "Notes",
                                                              isDirectory: false)))
        let lockItem = FolderItem(action: .systemAction(.lockScreen))
        var items = [appItem, webItem, fileItem, lockItem]

        #expect(appItem.action.isEditableInFolder)
        #expect(webItem.action.isEditableInFolder)
        #expect(fileItem.action.isEditableInFolder)
        #expect(!lockItem.action.isEditableInFolder)

        var editor = FolderItemEditorState()
        let startedLock = editor.beginEditing(item: lockItem)
        #expect(!startedLock)
        #expect(!editor.isEditing)

        // Edit webURL item in-place
        let startedWeb = editor.beginEditing(item: webItem)
        #expect(startedWeb)
        #expect(editor.editingItemID == webItem.id)
        if case .webURL(let id, var draft) = editor.session {
            draft.form.updateDisplayName("GitHub Repo")
            draft.selectedBrowserPath = ""
            editor.session = .webURL(itemID: id, draft: draft)
        } else {
            Issue.record("Expected webURL edit session")
        }

        let webSave = editor.saveWebURLEdit(installedBrowsers: [safari, chrome], to: &items)
        #expect((try? webSave.get()) != nil)
        #expect(!editor.isEditing)
        #expect(items.map(\.id) == [appItem.id, webItem.id, fileItem.id, lockItem.id])
        if case .webURL(let updatedWeb) = items[1].action {
            #expect(updatedWeb.urlString == "https://github.com")
            #expect(updatedWeb.displayName == "GitHub Repo")
            #expect(updatedWeb.preferredBrowser == nil)
            #expect(updatedWeb.cachedIconFileName == "gh.png")
        } else {
            Issue.record("Expected updated webURL at index 1")
        }

        // Edit file item in-place, including empty-name guard
        let startedFile = editor.beginEditing(item: fileItem)
        #expect(startedFile)
        editor.updateFileDisplayName("   ")
        #expect(!editor.canSaveFileEdit)
        let emptyFileSave = editor.saveFileEdit(to: &items)
        #expect(emptyFileSave == .failure(.emptyFileDisplayName))
        #expect(editor.isEditing)

        editor.applyFilePickerResult(.file(FileReference(path: "/tmp/docs",
                                                         displayName: "docs",
                                                         isDirectory: true)))
        editor.updateFileDisplayName("项目文档")
        let fileSave = editor.saveFileEdit(to: &items)
        #expect((try? fileSave.get()) != nil)
        #expect(!editor.isEditing)
        #expect(items.map(\.id) == [appItem.id, webItem.id, fileItem.id, lockItem.id])
        if case .file(let updatedFile) = items[2].action {
            #expect(updatedFile.path == "/tmp/docs")
            #expect(updatedFile.displayName == "项目文档")
            #expect(updatedFile.isDirectory)
        } else {
            Issue.record("Expected updated file at index 2")
        }
    }

    @Test
    func fileEditConvertsToAppWhenAppBundleIsPickedAndRespectsCancel() {
        let fileItem = FolderItem(action: .file(FileReference(path: "/tmp/report.pdf",
                                                              displayName: "Report",
                                                              isDirectory: false)))
        var items = [fileItem]
        var editor = FolderItemEditorState()

        let startedFirst = editor.beginEditing(item: fileItem)
        #expect(startedFirst)
        editor.applyFilePickerResult(.app(textEdit))
        #expect(editor.canSaveFileEdit)
        editor.cancelEditing()
        #expect(items == [fileItem])

        let startedSecond = editor.beginEditing(item: fileItem)
        #expect(startedSecond)
        editor.applyFilePickerResult(.app(textEdit))
        let result = editor.saveFileEdit(to: &items)
        #expect((try? result.get()) != nil)
        #expect(items.count == 1)
        #expect(items[0].id == fileItem.id)
        #expect(items[0].action == .app(textEdit))
    }

    @Test
    func fullSixItemFolderAllowsEditingAndAppReplacementPreservesIDAndOrder() {
        let itemsOriginal: [FolderItem] = [
            FolderItem(action: .app(safari)),
            FolderItem(action: .webURL(WebURLReference(urlString: "https://example.com", displayName: "Example"))),
            FolderItem(action: .file(FileReference(path: "/tmp", displayName: "Tmp", isDirectory: true))),
            FolderItem(action: .systemAction(.lockScreen)),
            FolderItem(action: .app(textEdit)),
            FolderItem(action: .webURL(WebURLReference(urlString: "https://apple.com", displayName: "Apple")))
        ]
        #expect(itemsOriginal.count == SlotFolder.maxItemCount)
        var items = itemsOriginal

        var editor = FolderItemEditorState()
        let targetAppItem = items[4]
        let started = editor.beginEditing(item: targetAppItem)
        #expect(started)
        let replaced = editor.applyAppReplacement(chrome, to: &items)
        #expect(replaced)
        #expect(!editor.isEditing)
        #expect(items.count == SlotFolder.maxItemCount)
        #expect(items.map(\.id) == itemsOriginal.map(\.id))
        #expect(items[4].action == .app(chrome))
    }

    @Test
    func deletingEditedItemExitsEditModeAndReorderTracksByID() {
        let item0 = FolderItem(action: .app(safari))
        let item1 = FolderItem(action: .webURL(WebURLReference(urlString: "https://linear.app", displayName: "Linear")))
        let item2 = FolderItem(action: .file(FileReference(path: "/tmp/a", displayName: "A", isDirectory: false)))
        var items = [item0, item1, item2]

        var editor = FolderItemEditorState()
        let started1 = editor.beginEditing(item: item1)
        #expect(started1)

        // Drag reorder moves edited item from index 1 to index 2 while editing
        FolderItemReorder.move(&items, from: 1, to: 2)
        let reconciledAfterMove = editor.reconcile(with: items)
        #expect(!reconciledAfterMove)
        #expect(editor.editingItemID == item1.id)

        // Deleting a different item keeps edit session alive
        let exitedOnOtherDelete = editor.deleteItem(id: item0.id, from: &items)
        #expect(!exitedOnOtherDelete)
        #expect(editor.editingItemID == item1.id)
        #expect(items.map(\.id) == [item2.id, item1.id])

        // Saving writes back to the new index of item1 (index 1), not stale index
        if case .webURL(let id, var draft) = editor.session {
            draft.form.updateDisplayName("Linear App")
            editor.session = .webURL(itemID: id, draft: draft)
        }
        let savedWeb = editor.saveWebURLEdit(installedBrowsers: [], to: &items)
        #expect((try? savedWeb.get()) != nil)
        #expect(items[0].id == item2.id)
        #expect(items[1].id == item1.id)
        #expect(items[1].displayName == "Linear App")

        // Deleting the currently edited item automatically exits edit mode
        let started2 = editor.beginEditing(item: item2)
        #expect(started2)
        let exitedOnTargetDelete = editor.deleteItem(id: item2.id, from: &items)
        #expect(exitedOnTargetDelete)
        #expect(!editor.isEditing)
        #expect(items.map(\.id) == [item1.id])
    }

    @Test
    func webURLDraftPreservesOrSwitchesPreferredBrowserAndCachedIcon() {
        let initial = WebURLReference(urlString: "https://github.com",
                                      displayName: "GitHub",
                                      preferredBrowser: missingBrowser,
                                      cachedIconFileName: "gh-cached.png")
        var draft = WebURLDraft(initialReference: initial)

        // Missing browser remains available and pre-selected alongside installed browsers
        let options = draft.availableBrowsers(installed: [safari, chrome])
        #expect(options.map(\.path) == [safari.path, chrome.path, missingBrowser.path])
        #expect(draft.selectedBrowser(installed: [safari, chrome]) == missingBrowser)

        // Renaming displayName preserves cachedIconFileName and missing browser
        draft.form.updateDisplayName("GitHub Work")
        let preserved = draft.buildReference(installedBrowsers: [safari, chrome])
        #expect(preserved?.cachedIconFileName == "gh-cached.png")
        #expect(preserved?.preferredBrowser == missingBrowser)
        #expect(preserved?.displayName == "GitHub Work")

        // Switching browser to Chrome updates preferredBrowser
        draft.selectedBrowserPath = chrome.path
        let switched = draft.buildReference(installedBrowsers: [safari, chrome])
        #expect(switched?.preferredBrowser == chrome)

        // Changing URL clears old cachedIconFileName and invalidates prior fetch generation
        let fetch1 = draft.form.beginMetadataFetch(force: true)!
        draft.form.updateURLInput("notion.so")
        #expect(draft.form.cachedIconFileName == nil)
        let staleApplied1 = draft.form.applyFetchedMetadata(generation: fetch1.generation,
                                                            requestedURL: fetch1.normalizedURL,
                                                            title: "GitHub",
                                                            cachedIconFileName: "gh-stale.png")
        #expect(!staleApplied1)

        // Reset advances generation so earlier fetch cannot land on empty/new form
        let fetch2 = draft.form.beginMetadataFetch(force: false)!
        draft.reset()
        #expect(draft.selectedBrowserPath == "")
        #expect(draft.initialPreferredBrowser == nil)
        let staleApplied2 = draft.form.applyFetchedMetadata(generation: fetch2.generation,
                                                            requestedURL: fetch2.normalizedURL,
                                                            title: "Notion",
                                                            cachedIconFileName: "notion.png")
        #expect(!staleApplied2)
    }

    @Test
    func folderIconCacheKeyRefreshesWhenFaviconlessWebURLDisplayNameChanges() {
        let before = WebURLReference(urlString: "https://example.com",
                                     displayName: "Example",
                                     cachedIconFileName: nil)
        let renamed = WebURLReference(urlString: "https://example.com",
                                      displayName: "My Portal",
                                      cachedIconFileName: nil)
        let withFavicon = WebURLReference(urlString: "https://example.com",
                                          displayName: "My Portal",
                                          cachedIconFileName: "portal.png")

        let keyBefore = FolderIconCacheKey.itemKey(for: .webURL(before))
        let keyRenamed = FolderIconCacheKey.itemKey(for: .webURL(renamed))
        let keyWithFavicon = FolderIconCacheKey.itemKey(for: .webURL(withFavicon))

        #expect(keyBefore != keyRenamed)
        #expect(keyRenamed != keyWithFavicon)

        let folderBefore = [FolderItem(action: .webURL(before))]
        let folderRenamed = [FolderItem(action: .webURL(renamed))]
        #expect(FolderIconCacheKey.folderSignature(items: folderBefore, side: 28)
                != FolderIconCacheKey.folderSignature(items: folderRenamed, side: 28))
    }
}
