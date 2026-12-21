import AppKit
import Foundation
import RingCore

extension SlotIconProvider {
    private static func prewarmCustomIconKey(_ customIcon: CustomSlotIcon?) -> String {
        switch customIcon {
        case nil:
            return ""
        case .symbol(let name, let color):
            return "sym:\(name):\(color.rawValue)"
        case .image(let fileName):
            return "img:\(fileName)"
        }
    }

    func prewarm(slots: [Slot], size: CGSize = CGSize(width: 64, height: 64), isDark: Bool = false) {
        let actions = slots.compactMap(\.action)
        var leafActions: [SlotAction] = []
        var folderActions: [SlotFolder] = []
        var seenLeafKeys = Set<String>()
        var seenSystemKinds = Set<SystemActionKind>()
        var needsShortcut = false

        func appendLeafIfNew(_ action: SlotAction) {
            switch action {
            case .app(let app):
                if seenLeafKeys.insert("app:\(app.path)").inserted {
                    leafActions.append(action)
                }
            case .file(let file):
                let iconKey = Self.prewarmCustomIconKey(file.customIcon)
                if seenLeafKeys.insert("file:\(file.path):\(iconKey):\(isDark)").inserted {
                    leafActions.append(action)
                }
            case .webURL(let web):
                let iconKey = Self.prewarmCustomIconKey(web.customIcon)
                if seenLeafKeys.insert("web:\(web.urlString):\(web.cachedIconFileName ?? ""):\(iconKey):\(isDark)").inserted {
                    leafActions.append(action)
                }
            case .systemAction(let kind):
                if seenSystemKinds.insert(kind).inserted {
                    leafActions.append(action)
                }
            case .shortcut(let shortcut):
                needsShortcut = true
                let iconKey = Self.prewarmCustomIconKey(shortcut.customIcon)
                if seenLeafKeys.insert("shortcut:\(shortcut.shortcutName):\(iconKey):\(isDark)").inserted {
                    leafActions.append(action)
                }
            case .folder:
                break
            }
        }

        for action in actions {
            if case .folder(let folder) = action {
                folderActions.append(folder)
                for item in folder.items {
                    appendLeafIfNew(item.action.asSlotAction)
                }
            } else {
                appendLeafIfNew(action)
            }
        }

        let immutableLeafActions = leafActions
        let immutableFolderActions = folderActions
        let shouldPrewarmShortcut = needsShortcut

        prewarmQueue.async { [weak self] in
            guard let self else { return }
            _ = self.cgImage(for: self.returnToPreviousAppIcon(size: size))
            if shouldPrewarmShortcut {
                _ = self.cgImage(for: self.shortcutIcon(size: size))
            }
            if immutableLeafActions.count > 1 {
                DispatchQueue.concurrentPerform(iterations: immutableLeafActions.count) { index in
                    let action = immutableLeafActions[index]
                    _ = self.cgImage(for: self.icon(for: action, size: size, isDark: isDark))
                }
            } else if let onlyAction = immutableLeafActions.first {
                _ = self.cgImage(for: self.icon(for: onlyAction, size: size, isDark: isDark))
            }
            for folder in immutableFolderActions {
                _ = self.cgImage(for: self.icon(for: folder, size: size, isDark: isDark))
            }
        }
    }

    func prewarm(candidates: [QuickAppCandidate], size: CGSize = CGSize(width: 44, height: 44)) {
        guard !candidates.isEmpty else { return }
        prewarmQueue.async { [weak self] in
            guard let self else { return }
            for candidate in candidates {
                _ = self.icon(for: candidate, size: size)
            }
        }
    }
}
