import Foundation

public enum RingPickerStringKey: String, RingLocalizableKey {
    // Tabs & Slot Type Badges
    case tabApps
    case tabWebURL
    case tabShortcuts
    case tabFolder
    case typeApp
    case typeWebURL
    case typeFile
    case typeDirectory
    case typeShortcut
    case typeSystem
    case typeSystemShort
    case typeShortcutShort

    // Common Controls
    case commonCancel
    case commonSave
    case commonAdd
    case commonDisplayName
    case commonTotalCount
    case commonEscHelp

    // QuickAppPickerView
    case appSearchPlaceholder
    case appScanning
    case appEmptyNone
    case appEmptyNoMatch
    case appBrowseInFinder
    case appKeyboardHint
    case appCustomAppButton
    case appCustomAppHelp

    // WebURLFormView
    case webDefaultBrowser
    case webBrowserMissing
    case webURLFieldTitle
    case webURLPlaceholder
    case webIconAndNameTitle
    case webNamePlaceholder
    case webFetching
    case webRefetchIcon
    case webCollapseIcon
    case webCustomIcon
    case webRestoreDefault
    case webOpenWithTitle
    case webFormatHelp
    case webNormalizedPreview
    case webValidPageURL
    case webValidAppLink

    // ShortcutTabView & AppleShortcutPickerView
    case shortcutAppleTitle
    case shortcutDoubleClickHint
    case shortcutSearchPlaceholder
    case shortcutRefresh
    case shortcutRefreshHelp
    case shortcutNotFoundOnMac
    case shortcutLoading
    case shortcutRetry
    case shortcutEmptyTitle
    case shortcutEmptySubtitle
    case shortcutOpenApp
    case shortcutNoMatch
    case shortcutNamePlaceholder
    case shortcutSelected
    case shortcutUse
    case shortcutSystemActionsTitle
    case shortcutFileFolderTitle
    case shortcutFooterHint
    case shortcutFilePrompt
    case shortcutRechoose
    case shortcutChoose
    case shortcutFileDisplayNamePlaceholder
    case shortcutSaveFileError

    // FolderPickerTabView, FolderItemRowView, FolderItemEditView
    case folderIconHelp
    case folderNamePlaceholder
    case folderIconCollapse
    case folderIconButton
    case folderIconButtonHelp
    case folderCountRatio
    case folderItemsHeader
    case folderEmptyHint
    case folderAddItemTitle
    case folderMaxReachedHint
    case folderChooseFileAppButton
    case folderSingleLayerHint
    case folderSaveButton
    case folderErrorMaxItems
    case folderErrorInvalidURL
    case folderErrorMissingName
    case folderRowEditing
    case folderRowEditHelp
    case folderRowDeleteHelp
    case folderItemFilterApps
    case folderItemCustomApp
    case folderItemCustomAppHelp
    case folderItemBrowseApp
    case folderItemEditTitle
    case folderItemEditingName
    case folderItemCancelEdit
    case folderItemSaveChanges
    case folderItemRechoose
    case folderItemConvertedToApp
    case folderItemDisplayNamePlaceholder

    // CustomIconPickerView & Open Panels
    case customIconModeDefault
    case customIconModeSymbol
    case customIconModeImage
    case customIconDefaultDescription
    case customIconModeA11y
    case customIconDone
    case customIconColorTitle
    case customIconChooseImage
    case customIconChangeImage
    case customIconImageApplied
    case customIconImageUnselected
    case customIconImageSpec
    case customIconSummarySymbol
    case customIconSummaryImage
    case customIconSummaryDefault
    case customIconLabel
    case openPanelChooseAppTitle
    case openPanelChooseFileTitle
    case openPanelChooseImageTitle
    case openPanelChooseButton

    public var pair: LocalizedPair {
        switch self {
        case .tabApps:
            return LocalizedPair(zh: "应用", en: "Apps")
        case .tabWebURL:
            return LocalizedPair(zh: "网址", en: "URL")
        case .tabShortcuts:
            return LocalizedPair(zh: "快捷功能", en: "Actions")
        case .tabFolder:
            return LocalizedPair(zh: "文件夹", en: "Folder")
        case .typeApp:
            return LocalizedPair(zh: "应用", en: "App")
        case .typeWebURL:
            return LocalizedPair(zh: "网址", en: "URL")
        case .typeFile:
            return LocalizedPair(zh: "文件", en: "File")
        case .typeDirectory:
            return LocalizedPair(zh: "目录", en: "Folder")
        case .typeShortcut:
            return LocalizedPair(zh: "快捷指令", en: "Shortcut")
        case .typeSystem:
            return LocalizedPair(zh: "系统", en: "System")
        case .typeSystemShort:
            return LocalizedPair(zh: "系统", en: "System")
        case .typeShortcutShort:
            return LocalizedPair(zh: "指令", en: "Shortcut")

        case .commonCancel:
            return LocalizedPair(zh: "取消", en: "Cancel")
        case .commonSave:
            return LocalizedPair(zh: "保存", en: "Save")
        case .commonAdd:
            return LocalizedPair(zh: "添加", en: "Add")
        case .commonDisplayName:
            return LocalizedPair(zh: "显示名称", en: "Display Name")
        case .commonTotalCount:
            return LocalizedPair(zh: "共 {0} 项", en: "{0} items")
        case .commonEscHelp:
            return LocalizedPair(zh: "按 ESC 键取消", en: "Press Esc to cancel")

        case .appSearchPlaceholder:
            return LocalizedPair(zh: "搜索要分配的 Mac 应用...", en: "Search Mac apps…")
        case .appScanning:
            return LocalizedPair(zh: "正在扫描已安装与运行中的应用…", en: "Scanning installed and running apps…")
        case .appEmptyNone:
            return LocalizedPair(zh: "未找到可用应用", en: "No apps found")
        case .appEmptyNoMatch:
            return LocalizedPair(zh: "未找到匹配“{0}”的应用", en: "No apps matching \"{0}\"")
        case .appBrowseInFinder:
            return LocalizedPair(zh: "使用访达浏览自选 .app…", en: "Browse for .app in Finder…")
        case .appKeyboardHint:
            return LocalizedPair(zh: "↑↓←→ 导航，Return 选定", en: "↑↓←→ Navigate, Return to select")
        case .appCustomAppButton:
            return LocalizedPair(zh: "自选 .app…", en: "Browse .app…")
        case .appCustomAppHelp:
            return LocalizedPair(zh: "从访达选择任意 .app 文件", en: "Choose any .app bundle from Finder")

        case .webDefaultBrowser:
            return LocalizedPair(zh: "系统默认浏览器", en: "System Default Browser")
        case .webBrowserMissing:
            return LocalizedPair(zh: "{0}（未找到）", en: "{0} (Not found)")
        case .webURLFieldTitle:
            return LocalizedPair(zh: "网址或应用链接", en: "Website or App Link")
        case .webURLPlaceholder:
            return LocalizedPair(zh: "例如 github.com 或 obsidian://open", en: "e.g. github.com or obsidian://open")
        case .webIconAndNameTitle:
            return LocalizedPair(zh: "图标与显示名称", en: "Icon & Display Name")
        case .webNamePlaceholder:
            return LocalizedPair(zh: "显示名称（默认使用网页标题或域名）", en: "Display name (defaults to page title or domain)")
        case .webFetching:
            return LocalizedPair(zh: "正在获取…", en: "Fetching…")
        case .webRefetchIcon:
            return LocalizedPair(zh: "重新获取图标", en: "Refetch Icon")
        case .webCollapseIcon:
            return LocalizedPair(zh: "收起图标", en: "Hide Icon")
        case .webCustomIcon:
            return LocalizedPair(zh: "自定义图标", en: "Custom Icon")
        case .webRestoreDefault:
            return LocalizedPair(zh: "恢复默认", en: "Reset")
        case .webOpenWithTitle:
            return LocalizedPair(zh: "打开方式", en: "Open With")
        case .webFormatHelp:
            return LocalizedPair(zh: "支持裸域名自动补全（如 github.com）、https:// 及自定义应用链接", en: "Supports bare domains (like github.com), https://, and custom app URLs")
        case .webNormalizedPreview:
            return LocalizedPair(zh: "将保存为：{0}", en: "Saves as: {0}")
        case .webValidPageURL:
            return LocalizedPair(zh: "网页地址格式有效", en: "Valid web URL")
        case .webValidAppLink:
            return LocalizedPair(zh: "应用链接格式有效", en: "Valid app URL")

        case .shortcutAppleTitle:
            return LocalizedPair(zh: "Apple 快捷指令", en: "Apple Shortcuts")
        case .shortcutDoubleClickHint:
            return LocalizedPair(zh: "双击指令可快速保存", en: "Double-click a shortcut to save")
        case .shortcutSearchPlaceholder:
            return LocalizedPair(zh: "搜索本机快捷指令...", en: "Search Shortcuts…")
        case .shortcutRefresh:
            return LocalizedPair(zh: "刷新", en: "Refresh")
        case .shortcutRefreshHelp:
            return LocalizedPair(zh: "重新扫描本机「快捷指令」列表", en: "Rescan Shortcuts on this Mac")
        case .shortcutNotFoundOnMac:
            return LocalizedPair(zh: "未在本机找到", en: "Not found on this Mac")
        case .shortcutLoading:
            return LocalizedPair(zh: "正在读取本机快捷指令…", en: "Loading Shortcuts…")
        case .shortcutRetry:
            return LocalizedPair(zh: "重试", en: "Retry")
        case .shortcutEmptyTitle:
            return LocalizedPair(zh: "本机暂无可用快捷指令", en: "No Shortcuts Available")
        case .shortcutEmptySubtitle:
            return LocalizedPair(zh: "可先在系统「快捷指令」App 中创建或启用指令，再点此刷新", en: "Create or enable shortcuts in the Shortcuts app, then click Refresh")
        case .shortcutOpenApp:
            return LocalizedPair(zh: "打开快捷指令", en: "Open Shortcuts")
        case .shortcutNoMatch:
            return LocalizedPair(zh: "未找到匹配“{0}”的快捷指令", en: "No shortcuts matching \"{0}\"")
        case .shortcutNamePlaceholder:
            return LocalizedPair(zh: "输入在圆环上显示的名称", en: "Name shown on the ring")
        case .shortcutSelected:
            return LocalizedPair(zh: "已选", en: "Selected")
        case .shortcutUse:
            return LocalizedPair(zh: "选用", en: "Select")
        case .shortcutSystemActionsTitle:
            return LocalizedPair(zh: "系统快捷动作", en: "System Actions")
        case .shortcutFileFolderTitle:
            return LocalizedPair(zh: "打开文件或文件夹", en: "Open File or Folder")
        case .shortcutFooterHint:
            return LocalizedPair(zh: "支持快捷指令、免权限系统动作及文件/文件夹（.app 自动转为应用）", en: "Supports Shortcuts, permission-free system actions, and files/folders (.app becomes App)")
        case .shortcutFilePrompt:
            return LocalizedPair(zh: "选择常用项目目录、文档或任意文件夹", en: "Choose a project folder, document, or directory")
        case .shortcutRechoose:
            return LocalizedPair(zh: "重新选择…", en: "Change…")
        case .shortcutChoose:
            return LocalizedPair(zh: "选择…", en: "Choose…")
        case .shortcutFileDisplayNamePlaceholder:
            return LocalizedPair(zh: "输入槽位名称", en: "Enter display name")
        case .shortcutSaveFileError:
            return LocalizedPair(zh: "请先选择文件或文件夹并填写名称", en: "Choose a file or folder and enter a display name first")

        case .folderIconHelp:
            return LocalizedPair(zh: "点击自定义文件夹图标", en: "Click to customize folder icon")
        case .folderNamePlaceholder:
            return LocalizedPair(zh: "输入文件夹名称（如：工作流）", en: "Folder name (e.g. Workflows)")
        case .folderIconCollapse:
            return LocalizedPair(zh: "收起", en: "Hide")
        case .folderIconButton:
            return LocalizedPair(zh: "图标", en: "Icon")
        case .folderIconButtonHelp:
            return LocalizedPair(zh: "自定义文件夹图标", en: "Customize folder icon")
        case .folderCountRatio:
            return LocalizedPair(zh: "{0} / {1} 项", en: "{0} / {1} items")
        case .folderItemsHeader:
            return LocalizedPair(zh: "文件夹内项目（拖动排序，顺时针沿外弧排列）", en: "Folder items (drag to reorder clockwise along outer arc)")
        case .folderEmptyHint:
            return LocalizedPair(zh: "暂无项目，可从下方添加最多 {0} 项", en: "No items yet. Add up to {0} items below.")
        case .folderAddItemTitle:
            return LocalizedPair(zh: "添加子项", en: "Add Item")
        case .folderMaxReachedHint:
            return LocalizedPair(zh: "已达到上限 {0} 项，可编辑、删除或拖动调整已有项目顺序", en: "Maximum of {0} items reached. Edit, remove, or drag items to reorder.")
        case .folderChooseFileAppButton:
            return LocalizedPair(zh: "选择文件、文件夹或应用...", en: "Choose File, Folder, or App…")
        case .folderSingleLayerHint:
            return LocalizedPair(zh: "仅支持单层子项，不可嵌套文件夹", en: "Single-level items only; nested folders are not supported")
        case .folderSaveButton:
            return LocalizedPair(zh: "保存文件夹", en: "Save Folder")
        case .folderErrorMaxItems:
            return LocalizedPair(zh: "最多支持 {0} 个项目", en: "Up to {0} items supported")
        case .folderErrorInvalidURL:
            return LocalizedPair(zh: "请输入有效网址", en: "Please enter a valid URL")
        case .folderErrorMissingName:
            return LocalizedPair(zh: "请先填写文件夹名称", en: "Please enter a folder name")
        case .folderRowEditing:
            return LocalizedPair(zh: "编辑中", en: "Editing")
        case .folderRowEditHelp:
            return LocalizedPair(zh: "编辑此子项", en: "Edit item")
        case .folderRowDeleteHelp:
            return LocalizedPair(zh: "删除此子项", en: "Remove item")
        case .folderItemFilterApps:
            return LocalizedPair(zh: "筛选应用...", en: "Filter apps…")
        case .folderItemCustomApp:
            return LocalizedPair(zh: "自选", en: "Browse")
        case .folderItemCustomAppHelp:
            return LocalizedPair(zh: "从访达浏览选择本地 .app 应用", en: "Browse Finder for a local .app")
        case .folderItemBrowseApp:
            return LocalizedPair(zh: "浏览 .app…", en: "Browse .app…")
        case .folderItemEditTitle:
            return LocalizedPair(zh: "编辑子项", en: "Edit Item")
        case .folderItemEditingName:
            return LocalizedPair(zh: "正在编辑：{0}", en: "Editing: {0}")
        case .folderItemCancelEdit:
            return LocalizedPair(zh: "取消编辑", en: "Cancel")
        case .folderItemSaveChanges:
            return LocalizedPair(zh: "保存修改", en: "Save Changes")
        case .folderItemRechoose:
            return LocalizedPair(zh: "重新选择…", en: "Change…")
        case .folderItemConvertedToApp:
            return LocalizedPair(zh: "已改选应用「{0}」，保存后将转为应用项", en: "Selected \"{0}\". Saving will convert this item to an app.")
        case .folderItemDisplayNamePlaceholder:
            return LocalizedPair(zh: "输入显示名称", en: "Enter display name")

        case .customIconModeDefault:
            return LocalizedPair(zh: "默认", en: "Default")
        case .customIconModeSymbol:
            return LocalizedPair(zh: "符号", en: "Symbol")
        case .customIconModeImage:
            return LocalizedPair(zh: "图片", en: "Image")
        case .customIconDefaultDescription:
            return LocalizedPair(zh: "使用该槽位类型的默认图标（文件夹自动显示 2×2 子项缩略图，网址使用网站图标）", en: "Uses the default icon for this slot type (2×2 thumbnail grid for folders, favicon for websites)")
        case .customIconModeA11y:
            return LocalizedPair(zh: "自定义图标模式 {0}", en: "Custom icon mode {0}")
        case .customIconDone:
            return LocalizedPair(zh: "完成", en: "Done")
        case .customIconColorTitle:
            return LocalizedPair(zh: "配色", en: "Color")
        case .customIconChooseImage:
            return LocalizedPair(zh: "选择本地图片…", en: "Choose Image…")
        case .customIconChangeImage:
            return LocalizedPair(zh: "更换本地图片…", en: "Change Image…")
        case .customIconImageApplied:
            return LocalizedPair(zh: "已应用自定义图片", en: "Custom image applied")
        case .customIconImageUnselected:
            return LocalizedPair(zh: "尚未选择图片，当前仍显示默认图标", en: "No image chosen yet; using default icon")
        case .customIconImageSpec:
            return LocalizedPair(zh: "支持 PNG、JPG、HEIC、TIFF、WebP、ICNS（≤ 10 MB），自动居中裁切为 256×256 PNG", en: "Supports PNG, JPG, HEIC, TIFF, WebP, and ICNS (≤ 10 MB), center-cropped to 256×256 PNG")
        case .customIconSummarySymbol:
            return LocalizedPair(zh: "自定义符号", en: "Custom Symbol")
        case .customIconSummaryImage:
            return LocalizedPair(zh: "自定义图片", en: "Custom Image")
        case .customIconSummaryDefault:
            return LocalizedPair(zh: "系统默认图标", en: "Default Icon")
        case .customIconLabel:
            return LocalizedPair(zh: "图标", en: "Icon")
        case .openPanelChooseAppTitle:
            return LocalizedPair(zh: "选择应用程序", en: "Choose Application")
        case .openPanelChooseFileTitle:
            return LocalizedPair(zh: "选择文件或文件夹", en: "Choose File or Folder")
        case .openPanelChooseImageTitle:
            return LocalizedPair(zh: "选择自定义图标图片", en: "Choose Custom Icon Image")
        case .openPanelChooseButton:
            return LocalizedPair(zh: "选择", en: "Choose")
        }
    }
}
