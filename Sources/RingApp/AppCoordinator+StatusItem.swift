import AppKit
import RingCore

extension AppCoordinator {
    // MARK: - Status item

    func syncStatusItemVisibility(show: Bool) {
        switch StatusItemVisibilityPolicy.action(show: show, hasStatusItem: statusItem != nil) {
        case .build:
            buildStatusItem()
        case .ensureVisible:
            statusItem?.isVisible = true
            installStatusRightClickMonitor()
            refreshMonitorStatus()
        case .remove:
            removeStatusItem()
        case .noop:
            if statusRightClickMonitor != nil {
                removeStatusItem()
            }
        }
    }

    func removeStatusItem() {
        if let statusRightClickMonitor {
            NSEvent.removeMonitor(statusRightClickMonitor)
        }
        statusRightClickMonitor = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
        statusMenu = nil
    }

    private func buildStatusItem() {
        removeStatusItem()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = true
        if let button = item.button {
            button.image = StatusItemIcon.makeImage(hasBadge: updateCoordinator?.presentation.showStatusBadge == true)
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.target = self
            button.action = #selector(statusItemLeftClick)
            button.sendAction(on: [.leftMouseUp])
        }
        // A status item with a menu never sends its button's action: the system shows the
        // menu on either click. The button is therefore left without a menu, its action is
        // the left click, and the right click is opened by the match below. Measured against
        // a real status button: attaching the menu to the button as a view menu, or adding
        // .rightMouseUp to sendAction(on:), opens nothing on a right click.
        statusMenu = NSMenu()
        statusItem = item
        installStatusRightClickMonitor()
        refreshMonitorStatus()
    }

    /// Only this process's right clicks, only in the status bar's own window, only inside the
    /// button: anything else is returned unchanged and keeps its normal path.
    private func installStatusRightClickMonitor() {
        guard statusRightClickMonitor == nil else { return }
        statusRightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown]) { [weak self] event in
            let shouldConsume = MainActor.assumeIsolated {
                // The window is bound here, not compared later: two nil windows are equal, so a
                // button that is not attached to a status bar window, or an event that has no
                // window, would otherwise be taken for the button's own click.
                guard let self,
                      let button = self.statusItem?.button,
                      let statusWindow = button.window,
                      let menu = self.statusMenu
                else { return false }
                let point = button.convert(event.locationInWindow, from: nil)
                guard StatusItemRightClick.belongs(windowMatches: event.window === statusWindow,
                                                   point: point,
                                                   buttonBounds: button.bounds)
                else { return false }
                // The real flip decides which edge is the bottom: a flipped button grows down, so
                // its maxY is the edge the menu opens under.
                let menuEdge = button.isFlipped ? button.bounds.maxY : button.bounds.minY
                // Menu tracking runs its own loop: the click must not continue to the button, or
                // the button would see it again while the menu is open.
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: menuEdge), in: button)
                return true
            }
            return shouldConsume ? nil : event
        }
    }

    /// The menu no longer carries a listener entry, so its tool tip is the only place the
    /// trigger and the listener's health are stated.
    func refreshMonitorStatus() {
        let name = trigger?.activeTitle ?? TriggerBinding.standard.shortTitle
        updateCoordinator?.applyStatusPresentation(
            to: statusItem, menu: statusMenu, monitorRunning: monitor.isRunning, triggerName: name,
            settingsTarget: self, openSettingsAction: #selector(openSettings),
            openAboutAction: #selector(openAboutSettings), quitAction: #selector(quit)
        )
    }

    @objc func statusItemLeftClick() { settingsController.open() }
    @objc func openSettings() { settingsController.open() }
    @objc func openAboutSettings() { settingsController.open(section: .about) }
}
