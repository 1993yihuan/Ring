import Foundation

extension LeafSlotAction {
    /// Whether this folder child item supports in-place editing in the folder configurator.
    /// System actions (such as lock screen) have no configurable fields and hide the edit button.
    public var isEditableInFolder: Bool {
        switch self {
        case .app, .webURL, .file, .shortcut:
            return true
        case .systemAction:
            return false
        }
    }
}

/// Shared draft model combining `WebURLFormState` with preferred-browser selection,
/// preserving missing/uninstalled browser references when editing existing items.
public struct WebURLDraft: Sendable, Equatable {
    public var form: WebURLFormState
    public var selectedBrowserPath: String
    public private(set) var initialPreferredBrowser: AppReference?

    public init(initialReference: WebURLReference? = nil) {
        self.form = WebURLFormState(initialReference: initialReference)
        self.selectedBrowserPath = initialReference?.preferredBrowser?.path ?? ""
        self.initialPreferredBrowser = initialReference?.preferredBrowser
    }

    public mutating func reset(initialReference: WebURLReference? = nil) {
        form.reset(initialReference: initialReference)
        selectedBrowserPath = initialReference?.preferredBrowser?.path ?? ""
        initialPreferredBrowser = initialReference?.preferredBrowser
    }

    /// Combines installed browsers with any saved browser from the initial reference
    /// so missing browsers remain selectable as "xxx（未找到）".
    public func availableBrowsers(installed: [AppReference]) -> [AppReference] {
        var list = installed
        if let saved = initialPreferredBrowser,
           !list.contains(where: { $0.path == saved.path }) {
            list.append(saved)
        }
        return list
    }

    public func selectedBrowser(installed: [AppReference]) -> AppReference? {
        guard !selectedBrowserPath.isEmpty else { return nil }
        return availableBrowsers(installed: installed).first(where: { $0.path == selectedBrowserPath })
    }

    public func buildReference(installedBrowsers: [AppReference]) -> WebURLReference? {
        form.buildReference(preferredBrowser: selectedBrowser(installed: installedBrowsers))
    }
}

public enum FolderEditError: Error, Equatable, Sendable {
    case notEditing
    case itemMissing
    case invalidWebURL
    case emptyFileDisplayName
    case missingFilePath
    case invalidShortcut

    public var message: String {
        switch self {
        case .notEditing:
            return RingLocalization.text(.folderEditNotEditing)
        case .itemMissing:
            return RingLocalization.text(.folderEditMissingItem)
        case .invalidWebURL:
            return RingLocalization.text(.folderEditInvalidURL)
        case .emptyFileDisplayName:
            return RingLocalization.text(.folderEditMissingDisplayName)
        case .missingFilePath:
            return RingLocalization.text(.folderEditMissingFile)
        case .invalidShortcut:
            return RingLocalization.text(.folderEditMissingShortcut)
        }
    }
}

/// Active in-place editing session for a single `FolderItem`, tracked by `itemID`
/// so drag-reordering during editing never writes back to a stale array index.
public enum FolderItemEditSession: Equatable, Sendable {
    case app(itemID: UUID, currentApp: AppReference)
    case webURL(itemID: UUID, draft: WebURLDraft)
    case file(itemID: UUID,
              originalFile: FileReference,
              path: String,
              displayName: String,
              isDirectory: Bool,
              bookmarkData: Data?,
              customIcon: CustomSlotIcon?,
              pendingAppReplacement: AppReference?)
    case shortcut(itemID: UUID, draft: ShortcutDraft)

    public var itemID: UUID {
        switch self {
        case .app(let itemID, _),
             .webURL(let itemID, _),
             .file(let itemID, _, _, _, _, _, _, _),
             .shortcut(let itemID, _):
            return itemID
        }
    }
}

/// Pure state machine governing in-place editing of folder child items.
public struct FolderItemEditorState: Equatable, Sendable {
    public var session: FolderItemEditSession?

    public init(session: FolderItemEditSession? = nil) {
        self.session = session
    }

    public var editingItemID: UUID? {
        session?.itemID
    }

    public var isEditing: Bool {
        session != nil
    }

    /// Starts editing `item` regardless of whether the folder has reached `SlotFolder.maxItemCount`.
    /// Returns `false` without entering edit mode for non-editable items such as `.systemAction`.
    @discardableResult
    public mutating func beginEditing(item: FolderItem) -> Bool {
        switch item.action {
        case .app(let app):
            session = .app(itemID: item.id, currentApp: app)
            return true
        case .webURL(let web):
            session = .webURL(itemID: item.id, draft: WebURLDraft(initialReference: web))
            return true
        case .file(let file):
            session = .file(itemID: item.id,
                            originalFile: file,
                            path: file.path,
                            displayName: file.displayName,
                            isDirectory: file.isDirectory,
                            bookmarkData: file.bookmarkData,
                            customIcon: file.customIcon,
                            pendingAppReplacement: nil)
            return true
        case .shortcut(let shortcut):
            session = .shortcut(itemID: item.id, draft: ShortcutDraft(initialReference: shortcut))
            return true
        case .systemAction:
            return false
        }
    }

    public mutating func cancelEditing() {
        session = nil
    }

    /// Deletes an item by ID and automatically exits edit mode if the deleted item was being edited.
    /// - Returns: `true` if edit mode was exited as a result.
    @discardableResult
    public mutating func deleteItem(id: UUID, from items: inout [FolderItem]) -> Bool {
        items.removeAll { $0.id == id }
        if editingItemID == id {
            session = nil
            return true
        }
        return false
    }

    /// Exits edit mode if the edited item is no longer present in `items`.
    @discardableResult
    public mutating func reconcile(with items: [FolderItem]) -> Bool {
        guard let id = editingItemID,
              !items.contains(where: { $0.id == id }) else {
            return false
        }
        session = nil
        return true
    }

    /// Replaces an `.app` item in-place (preserving `FolderItem.id` and current index) and exits edit mode.
    @discardableResult
    public mutating func applyAppReplacement(_ newApp: AppReference, to items: inout [FolderItem]) -> Bool {
        guard case .app(let itemID, _) = session else {
            return false
        }
        guard let index = items.firstIndex(where: { $0.id == itemID }) else {
            session = nil
            return false
        }
        items[index] = FolderItem(id: itemID, action: .app(newApp))
        session = nil
        return true
    }

    public mutating func updateFileDisplayName(_ newValue: String) {
        guard case .file(let itemID, let originalFile, let path, _, let isDirectory, let bookmarkData, let customIcon, let pendingApp) = session else {
            return
        }
        session = .file(itemID: itemID,
                        originalFile: originalFile,
                        path: path,
                        displayName: newValue,
                        isDirectory: isDirectory,
                        bookmarkData: bookmarkData,
                        customIcon: customIcon,
                        pendingAppReplacement: pendingApp)
    }

    public mutating func updateFileCustomIcon(_ customIcon: CustomSlotIcon?) {
        guard case .file(let itemID, let originalFile, let path, let displayName, let isDirectory, let bookmarkData, _, let pendingApp) = session else {
            return
        }
        session = .file(itemID: itemID,
                        originalFile: originalFile,
                        path: path,
                        displayName: displayName,
                        isDirectory: isDirectory,
                        bookmarkData: bookmarkData,
                        customIcon: customIcon,
                        pendingAppReplacement: pendingApp)
    }

    /// Applies a file-picker selection during `.file` editing. Picking a `.app` stages an automatic
    /// conversion to `.app` on save; picking a regular file or directory clears any staged conversion.
    public mutating func applyFilePickerResult(_ leaf: LeafSlotAction) {
        guard case .file(let itemID, let originalFile, _, _, _, _, let customIcon, _) = session else {
            return
        }
        switch leaf {
        case .file(let fileRef):
            session = .file(itemID: itemID,
                            originalFile: originalFile,
                            path: fileRef.path,
                            displayName: fileRef.displayName,
                            isDirectory: fileRef.isDirectory,
                            bookmarkData: fileRef.bookmarkData,
                            customIcon: fileRef.customIcon ?? customIcon,
                            pendingAppReplacement: nil)
        case .app(let appRef):
            session = .file(itemID: itemID,
                            originalFile: originalFile,
                            path: appRef.path,
                            displayName: appRef.displayName,
                            isDirectory: false,
                            bookmarkData: appRef.bookmarkData,
                            customIcon: nil,
                            pendingAppReplacement: appRef)
        case .webURL, .systemAction, .shortcut:
            break
        }
    }

    public var canSaveFileEdit: Bool {
        guard case .file(_, _, let path, let displayName, _, _, _, let pendingApp) = session else {
            return false
        }
        if pendingApp != nil {
            return true
        }
        return !path.isEmpty && !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public mutating func saveFileEdit(to items: inout [FolderItem]) -> Result<FolderItem, FolderEditError> {
        guard case .file(let itemID, _, let path, let displayName, let isDirectory, let bookmarkData, let customIcon, let pendingApp) = session else {
            return .failure(.notEditing)
        }
        guard let index = items.firstIndex(where: { $0.id == itemID }) else {
            session = nil
            return .failure(.itemMissing)
        }
        let updatedItem: FolderItem
        if let pendingApp {
            updatedItem = FolderItem(id: itemID, action: .app(pendingApp))
        } else {
            guard !path.isEmpty else {
                return .failure(.missingFilePath)
            }
            let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return .failure(.emptyFileDisplayName)
            }
            let updatedFile = FileReference(path: path,
                                            displayName: trimmed,
                                            isDirectory: isDirectory,
                                            bookmarkData: bookmarkData,
                                            customIcon: customIcon)
            updatedItem = FolderItem(id: itemID, action: .file(updatedFile))
        }
        items[index] = updatedItem
        session = nil
        return .success(updatedItem)
    }

    public mutating func saveWebURLEdit(installedBrowsers: [AppReference],
                                        to items: inout [FolderItem]) -> Result<FolderItem, FolderEditError> {
        guard case .webURL(let itemID, let draft) = session else {
            return .failure(.notEditing)
        }
        guard let index = items.firstIndex(where: { $0.id == itemID }) else {
            session = nil
            return .failure(.itemMissing)
        }
        guard let reference = draft.buildReference(installedBrowsers: installedBrowsers) else {
            return .failure(.invalidWebURL)
        }
        let updatedItem = FolderItem(id: itemID, action: .webURL(reference))
        items[index] = updatedItem
        session = nil
        return .success(updatedItem)
    }

    public mutating func saveShortcutEdit(to items: inout [FolderItem]) -> Result<FolderItem, FolderEditError> {
        guard case .shortcut(let itemID, let draft) = session else {
            return .failure(.notEditing)
        }
        guard let index = items.firstIndex(where: { $0.id == itemID }) else {
            session = nil
            return .failure(.itemMissing)
        }
        guard let reference = draft.buildReference() else {
            return .failure(.invalidShortcut)
        }
        let updatedItem = FolderItem(id: itemID, action: .shortcut(reference))
        items[index] = updatedItem
        session = nil
        return .success(updatedItem)
    }
}

/// Deterministic cache key builder for folder 2x2 preview thumbnails.
/// Ensures web items without cached favicons include `displayName` so fallback letter icons refresh.
public enum FolderIconCacheKey {
    public static func itemKey(for action: LeafSlotAction) -> String {
        switch action {
        case .app(let app):
            return encodeParts("a", [app.bundleIdentifier ?? "", app.path, app.displayName])
        case .webURL(let web):
            return encodeParts("w", [
                web.cachedIconFileName ?? "",
                web.urlString,
                web.displayName,
                web.customIcon?.cacheSignature ?? ""
            ])
        case .file(let file):
            return encodeParts("f", [
                file.path,
                file.isDirectory ? "1" : "0",
                file.displayName,
                file.customIcon?.cacheSignature ?? ""
            ])
        case .systemAction(let kind):
            return encodeParts("s", [kind.rawValue])
        case .shortcut(let shortcut):
            return encodeParts("k", [
                shortcut.shortcutIdentifier ?? "",
                shortcut.shortcutName,
                shortcut.displayName,
                shortcut.customIcon?.cacheSignature ?? ""
            ])
        }
    }

    public static func folderSignature(items: [FolderItem], side: Int, isDark: Bool = false) -> String {
        let parts = items.prefix(4).map { itemKey(for: $0.action) }.joined(separator: ";")
        return "folder:\(side):\(isDark ? "dark" : "light"):\(parts)"
    }

    private static func encodeParts(_ prefix: String, _ parts: [String]) -> String {
        let encoded = parts.map { "\($0.utf8.count):\($0)" }.joined(separator: ",")
        return "\(prefix):[\(encoded)]"
    }
}
