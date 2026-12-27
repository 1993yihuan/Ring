import Foundation

public enum RingCoreStringKey: String, RingLocalizableKey {
    // Language & Appearance & Size & Sections
    case languageSystem
    case appearanceSystem
    case appearanceLight
    case appearanceDark
    case ringSizeCompact
    case ringSizeStandard
    case ringSizeSpacious
    case sectionRing
    case sectionTriggers
    case sectionGeneral
    case sectionAbout

    // System Actions
    case systemActionLockScreen
    case systemActionScreenshot
    case systemActionToggleAppearance
    case systemActionToggleMute
    case systemActionSleepDisplay
    case systemActionSleepSystem
    case systemActionLockScreenDetail
    case systemActionScreenshotDetail
    case systemActionToggleAppearanceDetail
    case systemActionToggleMuteDetail
    case systemActionSleepDisplayDetail
    case systemActionSleepSystemDetail

    // Slot Fallbacks & Center Text & Previous App
    case folderFallbackName
    case webURLFallbackName
    case centerEmptyTitle
    case centerEmptyAction
    case centerEmptyFolder
    case centerFolderSubtitle
    case centerBrowserTabSubtitle
    case centerTabSwitchHold
    case centerTabSwitchClick
    case centerTabNewHold
    case centerTabNewClick
    case browserTabItemName
    case browserNewTabItemName
    case centerHoldToLaunch
    case centerClickToLaunch
    case previousAppFallback
    case returnToPreviousApp
    case returnToAppNamed

    // Status Item & Main Menu
    case statusUpdateAvailableA11y
    case shortcutA11y
    case menuSettings
    case menuHideApp
    case menuHideOthers
    case menuShowAll
    case menuQuitApp
    case menuEdit
    case menuUndo
    case menuRedo
    case menuCut
    case menuCopy
    case menuPaste
    case menuSelectAll
    case menuWindow
    case menuCloseWindow
    case menuMinimize

    // Custom Icon Colors
    case customColorBlue
    case customColorIndigo
    case customColorPurple
    case customColorPink
    case customColorRed
    case customColorOrange
    case customColorAmber
    case customColorGreen
    case customColorTeal
    case customColorSlate

    // Custom Icon Symbol Presets (36)
    case customSymbolFolder
    case customSymbolTray
    case customSymbolArchive
    case customSymbolDrive
    case customSymbolCloud
    case customSymbolCollection
    case customSymbolBuild
    case customSymbolTools
    case customSymbolTerminal
    case customSymbolCode
    case customSymbolCompute
    case customSymbolServer
    case customSymbolDocs
    case customSymbolManual
    case customSymbolNotes
    case customSymbolList
    case customSymbolBookmark
    case customSymbolTag
    case customSymbolWork
    case customSymbolCalendar
    case customSymbolRecent
    case customSymbolData
    case customSymbolDone
    case customSymbolQuick
    case customSymbolWeb
    case customSymbolLink
    case customSymbolBrowser
    case customSymbolSend
    case customSymbolFrequent
    case customSymbolFavorite
    case customSymbolPhotos
    case customSymbolMusic
    case customSymbolVideo
    case customSymbolSettings
    case customSymbolSecurity
    case customSymbolHome

    public var pair: LocalizedPair {
        switch self {
        case .languageSystem:
            return LocalizedPair(zh: "跟随系统", en: "System")
        case .appearanceSystem:
            return LocalizedPair(zh: "跟随系统", en: "System")
        case .appearanceLight:
            return LocalizedPair(zh: "浅色", en: "Light")
        case .appearanceDark:
            return LocalizedPair(zh: "深色", en: "Dark")
        case .ringSizeCompact:
            return LocalizedPair(zh: "紧凑", en: "Compact")
        case .ringSizeStandard:
            return LocalizedPair(zh: "标准", en: "Standard")
        case .ringSizeSpacious:
            return LocalizedPair(zh: "宽松", en: "Spacious")
        case .sectionRing:
            return LocalizedPair(zh: "环形设置", en: "Ring")
        case .sectionTriggers:
            return LocalizedPair(zh: "触发与手势", en: "Triggers")
        case .sectionGeneral:
            return LocalizedPair(zh: "通用设置", en: "General")
        case .sectionAbout:
            return LocalizedPair(zh: "关于", en: "About")

        case .systemActionLockScreen:
            return LocalizedPair(zh: "锁定屏幕", en: "Lock Screen")
        case .systemActionScreenshot:
            return LocalizedPair(zh: "区域截图", en: "Area Screenshot")
        case .systemActionToggleAppearance:
            return LocalizedPair(zh: "切换深浅色", en: "Toggle Appearance")
        case .systemActionToggleMute:
            return LocalizedPair(zh: "静音切换", en: "Toggle Mute")
        case .systemActionSleepDisplay:
            return LocalizedPair(zh: "关闭显示器", en: "Sleep Display")
        case .systemActionSleepSystem:
            return LocalizedPair(zh: "系统休眠", en: "Sleep Mac")
        case .systemActionLockScreenDetail:
            return LocalizedPair(zh: "松手即锁屏，无需辅助功能或输入监控权限", en: "Locks your screen on release without Accessibility or Input Monitoring permissions")
        case .systemActionScreenshotDetail:
            return LocalizedPair(zh: "框选区域截图到剪贴板，Esc 可取消", en: "Captures a selected region to the clipboard; press Esc to cancel")
        case .systemActionToggleAppearanceDetail:
            return LocalizedPair(zh: "在浅色与深色外观间快速切换，无需授权", en: "Switches between Light and Dark appearance with no extra permissions")
        case .systemActionToggleMuteDetail:
            return LocalizedPair(zh: "切换系统默认输出静音状态", en: "Toggles mute on the default audio output device")
        case .systemActionSleepDisplayDetail:
            return LocalizedPair(zh: "立即熄屏待机，唤醒后可恢复", en: "Turns off the display immediately; wake to resume")
        case .systemActionSleepSystemDetail:
            return LocalizedPair(zh: "让 Mac 立即进入系统睡眠", en: "Puts your Mac to sleep immediately")

        case .folderFallbackName:
            return LocalizedPair(zh: "文件夹", en: "Folder")
        case .webURLFallbackName:
            return LocalizedPair(zh: "网址", en: "Website")
        case .centerEmptyTitle:
            return LocalizedPair(zh: "空位", en: "Empty")
        case .centerEmptyAction:
            return LocalizedPair(zh: "点击取消", en: "Click to cancel")
        case .centerEmptyFolder:
            return LocalizedPair(zh: "空文件夹", en: "Empty folder")
        case .centerFolderSubtitle:
            return LocalizedPair(zh: "{0} 项 · 向外滑选", en: "{0} items · Slide out")
        case .centerBrowserTabSubtitle:
            return LocalizedPair(zh: "{0} 个标签 · 向外滑选", en: "{0} tabs · Slide out")
        case .centerTabSwitchHold:
            return LocalizedPair(zh: "松手切换", en: "Release to switch")
        case .centerTabSwitchClick:
            return LocalizedPair(zh: "点击切换", en: "Click to switch")
        case .centerTabNewHold:
            return LocalizedPair(zh: "松手新建标签", en: "Release to open new tab")
        case .centerTabNewClick:
            return LocalizedPair(zh: "点击新建标签", en: "Click to open new tab")
        case .browserTabItemName:
            return LocalizedPair(zh: "标签 {0}", en: "Tab {0}")
        case .browserNewTabItemName:
            return LocalizedPair(zh: "新建标签", en: "New Tab")
        case .centerHoldToLaunch:
            return LocalizedPair(zh: "松手启动", en: "Release to open")
        case .centerClickToLaunch:
            return LocalizedPair(zh: "点击启动", en: "Click to open")
        case .previousAppFallback:
            return LocalizedPair(zh: "上一个应用", en: "Previous App")
        case .returnToPreviousApp:
            return LocalizedPair(zh: "返回上一个应用", en: "Back to Previous App")
        case .returnToAppNamed:
            return LocalizedPair(zh: "返回 {0}", en: "Back to {0}")

        case .statusUpdateAvailableA11y:
            return LocalizedPair(zh: "Ring（有可用更新）", en: "Ring (Update Available)")
        case .shortcutA11y:
            return LocalizedPair(zh: "快捷指令", en: "Shortcut")
        case .menuSettings:
            return LocalizedPair(zh: "设置…", en: "Settings…")
        case .menuHideApp:
            return LocalizedPair(zh: "隐藏 {0}", en: "Hide {0}")
        case .menuHideOthers:
            return LocalizedPair(zh: "隐藏其他", en: "Hide Others")
        case .menuShowAll:
            return LocalizedPair(zh: "全部显示", en: "Show All")
        case .menuQuitApp:
            return LocalizedPair(zh: "退出 {0}", en: "Quit {0}")
        case .menuEdit:
            return LocalizedPair(zh: "编辑", en: "Edit")
        case .menuUndo:
            return LocalizedPair(zh: "撤销", en: "Undo")
        case .menuRedo:
            return LocalizedPair(zh: "重做", en: "Redo")
        case .menuCut:
            return LocalizedPair(zh: "剪切", en: "Cut")
        case .menuCopy:
            return LocalizedPair(zh: "拷贝", en: "Copy")
        case .menuPaste:
            return LocalizedPair(zh: "粘贴", en: "Paste")
        case .menuSelectAll:
            return LocalizedPair(zh: "全选", en: "Select All")
        case .menuWindow:
            return LocalizedPair(zh: "窗口", en: "Window")
        case .menuCloseWindow:
            return LocalizedPair(zh: "关闭窗口", en: "Close Window")
        case .menuMinimize:
            return LocalizedPair(zh: "最小化", en: "Minimize")

        case .customColorBlue:
            return LocalizedPair(zh: "蓝色", en: "Blue")
        case .customColorIndigo:
            return LocalizedPair(zh: "靛蓝", en: "Indigo")
        case .customColorPurple:
            return LocalizedPair(zh: "紫色", en: "Purple")
        case .customColorPink:
            return LocalizedPair(zh: "粉色", en: "Pink")
        case .customColorRed:
            return LocalizedPair(zh: "红色", en: "Red")
        case .customColorOrange:
            return LocalizedPair(zh: "橙色", en: "Orange")
        case .customColorAmber:
            return LocalizedPair(zh: "琥珀", en: "Amber")
        case .customColorGreen:
            return LocalizedPair(zh: "绿色", en: "Green")
        case .customColorTeal:
            return LocalizedPair(zh: "青绿", en: "Teal")
        case .customColorSlate:
            return LocalizedPair(zh: "石板灰", en: "Slate")

        case .customSymbolFolder:
            return LocalizedPair(zh: "文件夹", en: "Folder")
        case .customSymbolTray:
            return LocalizedPair(zh: "收件箱", en: "Inbox")
        case .customSymbolArchive:
            return LocalizedPair(zh: "归档", en: "Archive")
        case .customSymbolDrive:
            return LocalizedPair(zh: "磁盘", en: "Drive")
        case .customSymbolCloud:
            return LocalizedPair(zh: "云端", en: "Cloud")
        case .customSymbolCollection:
            return LocalizedPair(zh: "资料集", en: "Files")
        case .customSymbolBuild:
            return LocalizedPair(zh: "构建", en: "Build")
        case .customSymbolTools:
            return LocalizedPair(zh: "工具", en: "Tools")
        case .customSymbolTerminal:
            return LocalizedPair(zh: "终端", en: "Terminal")
        case .customSymbolCode:
            return LocalizedPair(zh: "代码", en: "Code")
        case .customSymbolCompute:
            return LocalizedPair(zh: "算力", en: "Compute")
        case .customSymbolServer:
            return LocalizedPair(zh: "服务器", en: "Server")
        case .customSymbolDocs:
            return LocalizedPair(zh: "文档", en: "Docs")
        case .customSymbolManual:
            return LocalizedPair(zh: "手册", en: "Guide")
        case .customSymbolNotes:
            return LocalizedPair(zh: "笔记", en: "Notes")
        case .customSymbolList:
            return LocalizedPair(zh: "清单", en: "List")
        case .customSymbolBookmark:
            return LocalizedPair(zh: "书签", en: "Bookmark")
        case .customSymbolTag:
            return LocalizedPair(zh: "标签", en: "Tag")
        case .customSymbolWork:
            return LocalizedPair(zh: "工作", en: "Work")
        case .customSymbolCalendar:
            return LocalizedPair(zh: "日程", en: "Calendar")
        case .customSymbolRecent:
            return LocalizedPair(zh: "最近", en: "Recent")
        case .customSymbolData:
            return LocalizedPair(zh: "数据", en: "Data")
        case .customSymbolDone:
            return LocalizedPair(zh: "完成", en: "Done")
        case .customSymbolQuick:
            return LocalizedPair(zh: "快捷", en: "Quick")
        case .customSymbolWeb:
            return LocalizedPair(zh: "网页", en: "Web")
        case .customSymbolLink:
            return LocalizedPair(zh: "链接", en: "Link")
        case .customSymbolBrowser:
            return LocalizedPair(zh: "浏览器", en: "Browser")
        case .customSymbolSend:
            return LocalizedPair(zh: "发送", en: "Send")
        case .customSymbolFrequent:
            return LocalizedPair(zh: "常用", en: "Featured")
        case .customSymbolFavorite:
            return LocalizedPair(zh: "收藏", en: "Favorite")
        case .customSymbolPhotos:
            return LocalizedPair(zh: "图片", en: "Photos")
        case .customSymbolMusic:
            return LocalizedPair(zh: "音乐", en: "Music")
        case .customSymbolVideo:
            return LocalizedPair(zh: "视频", en: "Video")
        case .customSymbolSettings:
            return LocalizedPair(zh: "设置", en: "Settings")
        case .customSymbolSecurity:
            return LocalizedPair(zh: "安全", en: "Security")
        case .customSymbolHome:
            return LocalizedPair(zh: "个人目录", en: "Home")
        }
    }
}
