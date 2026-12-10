import AppKit
import Foundation

/// Builds the status bar template icon with explicit sizing and a vector dashed-ring fallback
/// so dense or notched menu bars never collapse the status item or leave an invisible slot.
public enum StatusItemIcon {
    public static let symbolName = "circle.dashed"
    public static let symbolPointSize: CGFloat = 15
    public static let fallbackCanvasSize = NSSize(width: 18, height: 18)

    public static func makeImage(
        hasBadge: Bool = false,
        symbolLoader: (String, String?) -> NSImage? = { name, description in
            NSImage(systemSymbolName: name, accessibilityDescription: description)
        }
    ) -> NSImage {
        let base = makeBaseTemplateImage(symbolLoader: symbolLoader)
        guard hasBadge else { return base }
        return makeBadgedImage(from: base)
    }

    private static func makeBaseTemplateImage(
        symbolLoader: (String, String?) -> NSImage?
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

    /// Renders the template ring via `NSColor.labelColor` inside a transparency layer so the ring
    /// tracks light/dark menu bars dynamically while keeping the top-right update dot vivid red.
    private static func makeBadgedImage(from base: NSImage) -> NSImage {
        let targetSize = NSSize(
            width: max(base.size.width, fallbackCanvasSize.width),
            height: max(base.size.height, fallbackCanvasSize.height)
        )
        let image = NSImage(size: targetSize, flipped: false) { rect in
            let ringSize = base.size
            let ringRect = NSRect(
                x: rect.midX - ringSize.width / 2,
                y: rect.midY - ringSize.height / 2,
                width: ringSize.width,
                height: ringSize.height
            )
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                base.draw(in: ringRect, from: .zero, operation: .sourceOver, fraction: 1.0)
                ctx.setBlendMode(.sourceIn)
                NSColor.labelColor.setFill()
                ctx.fill(rect)
                ctx.endTransparencyLayer()
            } else {
                base.draw(in: ringRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            }

            let dotDiameter: CGFloat = 5.5
            let cutoutPadding: CGFloat = 1.0
            let dotRect = NSRect(
                x: rect.maxX - dotDiameter - 0.5,
                y: rect.maxY - dotDiameter - 0.5,
                width: dotDiameter,
                height: dotDiameter
            )
            let cutoutRect = dotRect.insetBy(dx: -cutoutPadding, dy: -cutoutPadding)
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.fillEllipse(in: cutoutRect)
                ctx.restoreGState()
            }
            NSColor(srgbRed: 1.0, green: 59.0 / 255.0, blue: 48.0 / 255.0, alpha: 1.0).setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = RingLocalization.text(.statusUpdateAvailableA11y)
        return image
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

    public static func activationPolicy(showDockIcon: Bool) -> NSApplication.ActivationPolicy {
        showDockIcon ? .regular : .accessory
    }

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
        let settingsItem = NSMenuItem(title: RingLocalization.text(.menuSettings), action: settingsAction, keyEquivalent: ",")
        settingsItem.target = settingsTarget
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let hideItem = NSMenuItem(title: RingLocalization.format(.menuHideApp, appName), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hideItem.target = NSApp
        appMenu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(title: RingLocalization.text(.menuHideOthers), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        hideOthersItem.target = NSApp
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(title: RingLocalization.text(.menuShowAll), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        showAllItem.target = NSApp
        appMenu.addItem(showAllItem)

        appMenu.addItem(.separator())
        let quitItem = NSMenuItem(title: RingLocalization.format(.menuQuitApp, appName), action: quitAction, keyEquivalent: "q")
        quitItem.target = quitTarget
        appMenu.addItem(quitItem)
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: RingLocalization.text(.menuEdit))
        editMenu.addItem(NSMenuItem(title: RingLocalization.text(.menuUndo), action: Selector(("undo:")), keyEquivalent: "z"))
        let redoItem = NSMenuItem(title: RingLocalization.text(.menuRedo), action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: RingLocalization.text(.menuCut), action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: RingLocalization.text(.menuCopy), action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: RingLocalization.text(.menuPaste), action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: RingLocalization.text(.menuSelectAll), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: RingLocalization.text(.menuWindow))
        windowMenu.addItem(NSMenuItem(title: RingLocalization.text(.menuCloseWindow), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowMenu.addItem(NSMenuItem(title: RingLocalization.text(.menuMinimize), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        return mainMenu
    }
}
