import AppKit
import Foundation

/// Builds the status bar template icon with explicit sizing and a vector dashed-ring fallback
/// so dense or notched menu bars never collapse the status item or leave an invisible slot.
public enum StatusItemIcon {
    public static let symbolName = "circle.dashed"
    public static let symbolPointSize: CGFloat = 15
    public static let fallbackCanvasSize = NSSize(width: 18, height: 18)

    public static func makeImage(
        symbolLoader: (String, String?) -> NSImage? = { name, description in
            NSImage(systemSymbolName: name, accessibilityDescription: description)
        }
    ) -> NSImage {
        if let base = symbolLoader(symbolName, "Ring") {
            let config = NSImage.SymbolConfiguration(pointSize: symbolPointSize, weight: .medium)
            let configured = base.withSymbolConfiguration(config) ?? base
            if configured.isValid, configured.size.width > 0, configured.size.height > 0 {
                configured.isTemplate = true
                configured.accessibilityDescription = "Ring"
                return configured
            }
        }
        return makeFallbackTemplateImage()
    }

    public static func makeFallbackTemplateImage(size: NSSize = fallbackCanvasSize) -> NSImage {
        let targetSize = NSSize(width: max(size.width, 1), height: max(size.height, 1))
        let image = NSImage(size: targetSize, flipped: false) { rect in
            let side = min(rect.width, rect.height)
            let inset = max(2.0, side * 0.14)
            let circleRect = CGRect(
                x: rect.midX - side / 2 + inset,
                y: rect.midY - side / 2 + inset,
                width: max(side - inset * 2, 1),
                height: max(side - inset * 2, 1)
            )
            let path = NSBezierPath(ovalIn: circleRect)
            path.lineWidth = max(1.4, side * 0.095)
            path.lineCapStyle = .round
            let dashLength = max(2.0, side * 0.13)
            let pattern: [CGFloat] = [dashLength, dashLength]
            path.setLineDash(pattern, count: pattern.count, phase: 0)
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ring"
        return image
    }
}

/// Application-level activation and window lifecycle policy shared between `AppCoordinator`
/// and automated unit tests.
public enum AppLifecyclePolicy {
    public static let activationPolicy: NSApplication.ActivationPolicy = .regular
    public static let terminatesAfterLastWindowClosed: Bool = false
    public static let opensSettingsOnLaunch: Bool = false

    public static func shouldOpenSettingsOnReopen(hasVisibleWindows: Bool) -> Bool {
        true
    }
}

/// Constructs the minimal native main menu needed by a `.regular` macOS application so
/// standard shortcuts (`⌘,`, `⌘H`, `⌘Q`, `⌘W`, `⌘M`, Undo/Cut/Copy/Paste/Select All) work cleanly.
public enum AppMainMenu {
    @MainActor
    public static func makeMainMenu(
        appName: String = "Ring",
        settingsTarget: AnyObject?,
        settingsAction: Selector,
        quitTarget: AnyObject?,
        quitAction: Selector
    ) -> NSMenu {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: appName)
        let settingsItem = NSMenuItem(title: "设置…", action: settingsAction, keyEquivalent: ",")
        settingsItem.target = settingsTarget
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let hideItem = NSMenuItem(title: "隐藏 \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hideItem.target = NSApp
        appMenu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        hideOthersItem.target = NSApp
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(title: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        showAllItem.target = NSApp
        appMenu.addItem(showAllItem)

        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: "退出 \(appName)", action: quitAction, keyEquivalent: "q")
        quitItem.target = quitTarget
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(NSMenuItem(title: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        return mainMenu
    }
}
