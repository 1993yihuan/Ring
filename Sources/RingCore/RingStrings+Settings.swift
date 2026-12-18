import Foundation

public enum RingSettingsStringKey: String, RingLocalizableKey {
    // Window & Sidebar
    case settingsWindowTitle
    case updateWindowTitle
    case sidebarUpdateBadgeA11y

    // General Settings Page
    case generalHeadingTitle
    case generalHeadingSubtitle
    case generalAppearanceTitle
    case generalAppearanceSubtitle
    case generalAppearanceA11y
    case generalLanguageTitle
    case generalLanguageSubtitle
    case generalLanguageA11y
    case generalConfigStorageTitle
    case generalConfigStorageSubtitle
    case generalRevealInFinder
    case generalShowDockIconTitle
    case generalShowDockIconSubtitle
    case generalShowDockIconDisabledHint
    case generalShowMenuBarTitle
    case generalShowMenuBarSubtitle
    case generalShowMenuBarDisabledHint
    case generalLaunchAtLoginTitle
    case generalLaunchAtLoginSubtitle
    case generalLaunchAtLoginApprovalFallback
    case generalOpenSystemSettings
    case generalHapticTitle
    case generalHapticSubtitle
    case generalReturnPreviousTitle
    case generalReturnPreviousSubtitle
    case generalShowAppBadgesTitle
    case generalShowAppBadgesSubtitle

    // Ring Settings Page
    case ringPageTitle
    case ringConfiguredCount
    case ringPreviewAnimation
    case ringPreviewAnimationHelp
    case ringVisibleSlots
    case ringVisibleSlotsA11y
    case ringEntranceDuration
    case ringEntranceDurationUnitMs
    case ringEntranceDurationHelp
    case ringSizeTitle
    case ringSizeA11y
    case ringSizeToast
    case ringCenterLabelTitle
    case ringCenterLabelHelp
    case ringFooterDragReorder
    case ringFooterEditOrReplace
    case ringFooterRemove
    case ringFooterCurrentTrigger
    case ringTriggerDoubleCmd
    case ringTriggerDoubleOpt
    case ringToastZeroMs
    case ringToastReduceMotion
    case ringToastPreviewing
    case ringToastDropAssigned
    case ringToastDropReplaced
    case ringFooterOpenConfigDir
    case ringFooterOpenConfigDirHelp
    case ringFooterAllSaved

    // Ring Preview Center Hub
    case previewEdit
    case previewReplace
    case previewFolderSummary
    case previewSlotIndex
    case previewActionSlotA11y
    case previewActionSlotHint
    case previewRemove
    case previewRemoveA11y
    case previewRemoveHint
    case previewSlotDetailA11y
    case previewEmptyPrimary
    case previewEmptySecondary
    case previewEmptyA11y
    case previewBrokenTarget
    case previewBrokenTargetA11y

    // Triggers Settings Page
    case triggersHeadingTitle
    case triggersHeadingSubtitle
    case triggersLaunchMethodTitle
    case triggersDoubleOptionTitle
    case triggersDoubleOptionDetail
    case triggersDoubleCommandTitle
    case triggersDoubleCommandDetail
    case triggersCombinationTitle
    case triggersCombinationDetailHelp
    case triggersCombinationSubtitle
    case triggersCancel
    case triggersRerecord
    case triggersRecord
    case triggersUnset
    case triggersWaitingRelease
    case triggersPressCombination
    case triggersResetDefault
    case triggersSaveHint
    case triggersFallbackActive

    // About & Update Prompt
    case aboutVersionLine
    case aboutTagline
    case aboutCheckUpdates
    case aboutRecheck
    case aboutUpdateNow
    case aboutCancelDownload
    case aboutChecking
    case aboutUpToDate
    case aboutNewVersionAvailable
    case aboutDownloadingProgress
    case aboutInstallingRestart
    case aboutAutoCheckTitle
    case aboutAutoCheckSubtitle
    case aboutSkippedVersion
    case aboutRestoreReminder
    case aboutOpenGitHub
    case updateReleaseNotesHeading
    case updatePromptHeading
    case updateSkipVersion
    case updateRemindLater
    case updateRetryCheck

    public var pair: LocalizedPair {
        switch self {
        case .settingsWindowTitle:
            return LocalizedPair(zh: "Ring 设置", en: "Ring Settings")
        case .updateWindowTitle:
            return LocalizedPair(zh: "发现新版本", en: "Update Available")
        case .sidebarUpdateBadgeA11y:
            return LocalizedPair(zh: "有可用更新", en: "Update available")

        case .generalHeadingTitle:
            return LocalizedPair(zh: "通用设置", en: "General")
        case .generalHeadingSubtitle:
            return LocalizedPair(
                zh: "外观模式、界面语言、本地配置文件、开机自启动、图标显示方式与触控反馈偏好",
                en: "Appearance, language, local configuration, launch at login, icon visibility, and feedback preferences"
            )
        case .generalAppearanceTitle:
            return LocalizedPair(zh: "外观模式", en: "Appearance")
        case .generalAppearanceSubtitle:
            return LocalizedPair(zh: "跟随 macOS 系统深浅色，或固定为浅色、深色界面与圆环。", en: "Match macOS appearance, or lock settings and the ring to Light or Dark.")
        case .generalAppearanceA11y:
            return LocalizedPair(zh: "外观模式 {0}", en: "Appearance {0}")
        case .generalLanguageTitle:
            return LocalizedPair(zh: "界面语言", en: "Language")
        case .generalLanguageSubtitle:
            return LocalizedPair(zh: "跟随系统语言，或固定为简体中文与 English，切换后立即生效。", en: "Follow macOS language or lock to Simplified Chinese or English immediately.")
        case .generalLanguageA11y:
            return LocalizedPair(zh: "界面语言 {0}", en: "Language {0}")
        case .generalConfigStorageTitle:
            return LocalizedPair(zh: "配置文件存储", en: "Configuration File")
        case .generalConfigStorageSubtitle:
            return LocalizedPair(zh: "槽位与触发配置保存在本地 JSON 文件中，支持直接在访达中查阅或备份。", en: "Slots and trigger preferences are stored as local JSON files for easy backup.")
        case .generalRevealInFinder:
            return LocalizedPair(zh: "在访达中显示", en: "Reveal in Finder")
        case .generalShowDockIconTitle:
            return LocalizedPair(zh: "在 Dock 显示图标", en: "Show Dock Icon")
        case .generalShowDockIconSubtitle:
            return LocalizedPair(zh: "在程序坞显示 Ring 图标；关闭后将以纯菜单栏模式运行", en: "Show Ring in the Dock; turn off to run as a menu-bar-only app")
        case .generalShowDockIconDisabledHint:
            return LocalizedPair(zh: "菜单栏图标已关闭，需保留 Dock 图标作为设置入口", en: "Menu bar icon is hidden; keep the Dock icon to open Settings")
        case .generalShowMenuBarTitle:
            return LocalizedPair(zh: "在菜单栏显示图标", en: "Show Menu Bar Icon")
        case .generalShowMenuBarSubtitle:
            return LocalizedPair(zh: "在顶部菜单栏显示 Ring 图标；左键打开设置，右键可退出", en: "Show Ring in the menu bar; click to open Settings or right-click to quit")
        case .generalShowMenuBarDisabledHint:
            return LocalizedPair(zh: "Dock 图标已关闭，需保留菜单栏图标作为设置入口", en: "Dock icon is hidden; keep the menu bar icon to open Settings")
        case .generalLaunchAtLoginTitle:
            return LocalizedPair(zh: "开机自启动", en: "Launch at Login")
        case .generalLaunchAtLoginSubtitle:
            return LocalizedPair(zh: "登录 macOS 时自动启动 Ring", en: "Automatically launch Ring when logging in to macOS")
        case .generalLaunchAtLoginApprovalFallback:
            return LocalizedPair(zh: "已在系统登录项登记，请在「系统设置 → 通用 → 登录项与扩展」中允许 Ring 后才会开机自启动。", en: "Registered as a login item. Allow Ring in System Settings → General → Login Items & Extensions to start at login.")
        case .generalOpenSystemSettings:
            return LocalizedPair(zh: "打开系统设置", en: "Open System Settings")
        case .generalHapticTitle:
            return LocalizedPair(zh: "触控板切档触感反馈", en: "Trackpad Haptic Feedback")
        case .generalHapticSubtitle:
            return LocalizedPair(
                zh: "指针划过不同主环槽位或外弧文件夹子项时触发 Force Touch 切档触感反馈",
                en: "Trigger Force Touch detent feedback when crossing main-ring slots or outer-arc folder items"
            )
        case .generalReturnPreviousTitle:
            return LocalizedPair(zh: "前台应用再选时返回上一个应用", en: "Return to Previous App")
        case .generalReturnPreviousSubtitle:
            return LocalizedPair(zh: "当前应用已在最前台时，悬停显示返回图标，松手切回上一个应用", en: "When selecting the active frontmost app, show a back badge and switch to the previous app")
        case .generalShowAppBadgesTitle:
            return LocalizedPair(zh: "显示应用角标", en: "Show App Badges")
        case .generalShowAppBadgesSubtitle:
            return LocalizedPair(zh: "打开工作台时同步展示运行中应用的未读数字或红点角标", en: "Display unread counts and dot badges for running apps when opening the ring")

        case .ringPageTitle:
            return LocalizedPair(zh: "环形槽位", en: "Ring Slots")
        case .ringConfiguredCount:
            return LocalizedPair(zh: "已配置 {0} / {1}", en: "{0} / {1} configured")
        case .ringPreviewAnimation:
            return LocalizedPair(zh: "预览动画", en: "Preview")
        case .ringPreviewAnimationHelp:
            return LocalizedPair(zh: "按当前展开时长预览轻盈开合动画", en: "Preview the opening animation using the current duration")
        case .ringVisibleSlots:
            return LocalizedPair(zh: "可见位置数", en: "Visible Slots")
        case .ringVisibleSlotsA11y:
            return LocalizedPair(zh: "可见位置数 {0}", en: "Visible slots {0}")
        case .ringEntranceDuration:
            return LocalizedPair(zh: "展开时长", en: "Open Duration")
        case .ringEntranceDurationUnitMs:
            return LocalizedPair(zh: "{0} 毫秒", en: "{0} ms")
        case .ringEntranceDurationHelp:
            return LocalizedPair(zh: "0 表示立即显示（范围 0–2000 毫秒）", en: "0 shows immediately (range 0–2000 ms)")
        case .ringSizeTitle:
            return LocalizedPair(zh: "圆环尺寸", en: "Ring Size")
        case .ringSizeA11y:
            return LocalizedPair(zh: "圆环尺寸 {0}", en: "Ring size {0}")
        case .ringSizeToast:
            return LocalizedPair(zh: "圆环尺寸已设为「{0}」（外径 {1} pt）", en: "Ring size set to {0} ({1} pt)")
        case .ringCenterLabelTitle:
            return LocalizedPair(zh: "圆环中心显示文字", en: "Center Label")
        case .ringCenterLabelHelp:
            return LocalizedPair(zh: "关闭后一并隐藏应用名、空位等所有环心文字", en: "Hide all center labels including app names and empty slot hints")
        case .ringFooterDragReorder:
            return LocalizedPair(zh: "拖拽重排", en: "Drag to reorder")
        case .ringFooterEditOrReplace:
            return LocalizedPair(zh: "编辑/更换", en: "Edit / Replace")
        case .ringFooterRemove:
            return LocalizedPair(zh: "移除", en: "Remove")
        case .ringFooterCurrentTrigger:
            return LocalizedPair(zh: "当前触发：", en: "Trigger:")
        case .ringTriggerDoubleCmd:
            return LocalizedPair(zh: "双击 ⌘", en: "Double ⌘")
        case .ringTriggerDoubleOpt:
            return LocalizedPair(zh: "双击 ⌥", en: "Double ⌥")
        case .ringToastZeroMs:
            return LocalizedPair(zh: "展开时长为 0 ms（立即显示）", en: "Duration is 0 ms (instant)")
        case .ringToastReduceMotion:
            return LocalizedPair(zh: "已开启「减弱动态效果」（立即显示）", en: "Reduce Motion enabled (instant)")
        case .ringToastPreviewing:
            return LocalizedPair(zh: "正在预览「轻盈开合」（{0} ms）", en: "Previewing opening animation ({0} ms)")
        case .ringToastDropAssigned:
            return LocalizedPair(zh: "已将「{0}」放入第 {1} 位", en: "Added \"{0}\" to Slot {1}")
        case .ringToastDropReplaced:
            return LocalizedPair(zh: "已将第 {1} 位替换为「{0}」", en: "Replaced Slot {1} with \"{0}\"")
        case .ringFooterOpenConfigDir:
            return LocalizedPair(zh: "打开配置目录", en: "Open Config Folder")
        case .ringFooterOpenConfigDirHelp:
            return LocalizedPair(zh: "在访达中显示 configuration.json", en: "Reveal configuration.json in Finder")
        case .ringFooterAllSaved:
            return LocalizedPair(zh: "所有更改已保存", en: "All changes saved")

        case .previewEdit:
            return LocalizedPair(zh: "编辑", en: "Edit")
        case .previewReplace:
            return LocalizedPair(zh: "更换", en: "Replace")
        case .previewFolderSummary:
            return LocalizedPair(zh: "{0} · {1} 项", en: "{0} · {1} items")
        case .previewSlotIndex:
            return LocalizedPair(zh: "第 {0} 位", en: "Slot {0}")
        case .previewActionSlotA11y:
            return LocalizedPair(zh: "{0}槽位", en: "{0} slot")
        case .previewActionSlotHint:
            return LocalizedPair(zh: "点击{0}第 {1} 位内容", en: "Click to {0} slot {1}")
        case .previewRemove:
            return LocalizedPair(zh: "移除", en: "Remove")
        case .previewRemoveA11y:
            return LocalizedPair(zh: "移除槽位", en: "Remove slot")
        case .previewRemoveHint:
            return LocalizedPair(zh: "点击移除第 {0} 位内容", en: "Click to remove slot {0}")
        case .previewSlotDetailA11y:
            return LocalizedPair(zh: "第 {0} 槽位详情", en: "Slot {0} details")
        case .previewEmptyPrimary:
            return LocalizedPair(zh: "点击槽位编辑", en: "Click a slot to edit")
        case .previewEmptySecondary:
            return LocalizedPair(zh: "拖拽可调换顺序", en: "Drag to reorder")
        case .previewEmptyA11y:
            return LocalizedPair(zh: "点击槽位编辑，拖拽可调换顺序", en: "Click a slot to edit, drag to reorder")
        case .previewBrokenTarget:
            return LocalizedPair(zh: "路径已失效", en: "Target not found")
        case .previewBrokenTargetA11y:
            return LocalizedPair(zh: "第 {0} 槽位路径已失效", en: "Slot {0} target not found")

        case .triggersHeadingTitle:
            return LocalizedPair(zh: "触发与手势", en: "Triggers & Gestures")
        case .triggersHeadingSubtitle:
            return LocalizedPair(zh: "自定义唤出 Ring 环形启动器的快捷键与指针交互方式", en: "Customize the shortcut and pointer behavior used to summon Ring")
        case .triggersLaunchMethodTitle:
            return LocalizedPair(zh: "启动方式", en: "Activation Method")
        case .triggersDoubleOptionTitle:
            return LocalizedPair(zh: "双击 Option", en: "Double-Tap Option")
        case .triggersDoubleOptionDetail:
            return LocalizedPair(zh: "连续按两次同一侧 Option 打开环形；第二次按住时移动指针选择，松开启动。", en: "Tap the same Option key twice to open Ring; hold on the second tap, aim, and release to launch.")
        case .triggersDoubleCommandTitle:
            return LocalizedPair(zh: "双击 Command", en: "Double-Tap Command")
        case .triggersDoubleCommandDetail:
            return LocalizedPair(zh: "连续按两次同一侧 Command，操作与 Option 相同。按住 Command 时系统可能显示「键入以使用 Siri」提示，Ring 不改变系统行为。", en: "Tap the same Command key twice, just like Option. macOS may show a \"Type to Siri\" prompt while holding Command.")
        case .triggersCombinationTitle:
            return LocalizedPair(zh: "自定义组合键", en: "Custom Shortcut")
        case .triggersCombinationDetailHelp:
            return LocalizedPair(zh: "⌘Space、⌃Space、⌘Tab 等系统组合会被拒绝。Shift 加字母等于大写输入，Option 加字母可能产生特殊字符或参与输入法组合。录制时只接收本窗口按键，按 Esc 取消；注册成功表示系统接受了该组合，不保证每个应用都会送达。", en: "Reserved system shortcuts such as ⌘Space, ⌃Space, and ⌘Tab are rejected. Shift+letter types uppercase and Option+letter may trigger special characters or IME input. Recording captures keys in this window only (Esc cancels). Successful registration means macOS accepted the shortcut, though individual apps may still intercept it.")
        case .triggersCombinationSubtitle:
            return LocalizedPair(zh: "单修饰键（⌘ / ⌃ / ⌥ / ⇧）加普通键；按住唤出、先松任意键启动，按 Esc 取消录制。", en: "One modifier (⌘ / ⌃ / ⌥ / ⇧) plus a regular key; hold to open, release either key to launch, Esc cancels.")
        case .triggersCancel:
            return LocalizedPair(zh: "取消", en: "Cancel")
        case .triggersRerecord:
            return LocalizedPair(zh: "重新录制", en: "Re-record")
        case .triggersRecord:
            return LocalizedPair(zh: "录制", en: "Record")
        case .triggersUnset:
            return LocalizedPair(zh: "未设置", en: "Not Set")
        case .triggersWaitingRelease:
            return LocalizedPair(zh: "已保存，松开按键…", en: "Saved, release keys…")
        case .triggersPressCombination:
            return LocalizedPair(zh: "请按下组合键…", en: "Press shortcut…")
        case .triggersResetDefault:
            return LocalizedPair(zh: "恢复默认（双击 Option）", en: "Reset to Default (Double-Tap Option)")
        case .triggersSaveHint:
            return LocalizedPair(zh: "选择立即生效，保存在配置目录的 trigger.json；重启 Ring 后继续使用。", en: "Changes apply immediately and are saved to trigger.json across restarts.")
        case .triggersFallbackActive:
            return LocalizedPair(zh: "当前实际生效：{0}；保存的选择是 {1}。", en: "Active now: {0}; saved preference: {1}.")

        case .aboutVersionLine:
            return LocalizedPair(zh: "版本 {0}", en: "Version {0}")
        case .aboutTagline:
            return LocalizedPair(zh: "专为 macOS 打造的极速环形应用启动器，让高频应用切换如肌肉记忆般顺滑。", en: "A fast, lightweight radial launcher for macOS that turns app switching into muscle memory.")
        case .aboutCheckUpdates:
            return LocalizedPair(zh: "检查更新", en: "Check for Updates")
        case .aboutRecheck:
            return LocalizedPair(zh: "重新检查", en: "Check Again")
        case .aboutUpdateNow:
            return LocalizedPair(zh: "立即更新", en: "Update Now")
        case .aboutCancelDownload:
            return LocalizedPair(zh: "取消下载", en: "Cancel Download")
        case .aboutChecking:
            return LocalizedPair(zh: "正在检查…", en: "Checking…")
        case .aboutUpToDate:
            return LocalizedPair(zh: "已是最新版本（{0}）", en: "You're up to date ({0})")
        case .aboutNewVersionAvailable:
            return LocalizedPair(zh: "有新版本 {0}", en: "Version {0} available")
        case .aboutDownloadingProgress:
            return LocalizedPair(zh: "正在下载 {0}%", en: "Downloading {0}%")
        case .aboutInstallingRestart:
            return LocalizedPair(zh: "正在安装，完成后将自动重启。", en: "Installing. Ring will relaunch automatically.")
        case .aboutAutoCheckTitle:
            return LocalizedPair(zh: "自动检查更新", en: "Check Automatically")
        case .aboutAutoCheckSubtitle:
            return LocalizedPair(zh: "每 24 小时在后台静默检查新版本", en: "Check for new releases in the background every 24 hours")
        case .aboutSkippedVersion:
            return LocalizedPair(zh: "已跳过版本 v{0}", en: "Skipped version v{0}")
        case .aboutRestoreReminder:
            return LocalizedPair(zh: "恢复提醒", en: "Restore Reminder")
        case .aboutOpenGitHub:
            return LocalizedPair(zh: "访问 GitHub 仓库", en: "Open GitHub Repository")
        case .updateReleaseNotesHeading:
            return LocalizedPair(zh: "更新内容", en: "Release Notes")
        case .updatePromptHeading:
            return LocalizedPair(zh: "发现 Ring 新版本", en: "A New Version of Ring is Available")
        case .updateSkipVersion:
            return LocalizedPair(zh: "跳过此版本", en: "Skip This Version")
        case .updateRemindLater:
            return LocalizedPair(zh: "稍后提醒", en: "Remind Me Later")
        case .updateRetryCheck:
            return LocalizedPair(zh: "重试检查", en: "Try Again")
        }
    }
}
