import Foundation

public enum RingMessageStringKey: String, RingLocalizableKey {
    // Configuration & CustomSlotIcon Validation
    case configUnsupportedSchema
    case configTooManySlots
    case configInvalidVisibleCount
    case configDuplicateSlotID
    case configInvalidReference
    case configInvalidEntranceDuration
    case configDecodingError
    case configEmptyFolderName
    case configFolderTooManyItems
    case configEmptyAppPath
    case configEmptyAppName
    case configEmptyWebName
    case configInvalidBrowser
    case configEmptyFilePath
    case configEmptyFileName
    case configEmptyShortcutName
    case configEmptyShortcutDisplayName
    case configEmptyCustomSymbol
    case configInvalidCustomImageFileName

    // ControlledProcess
    case processLaunchFailed
    case processTimedOut
    case processCancelled
    case processUnresponsive
    case suffixWithDetail

    // FolderItemEditor
    case folderEditNotEditing
    case folderEditMissingItem
    case folderEditInvalidURL
    case folderEditMissingDisplayName
    case folderEditMissingFile
    case folderEditMissingShortcut

    // LoginItemController
    case loginItemRequiresApproval
    case loginItemInvalidBundle
    case loginItemEnableFailedVerify
    case loginItemDisableFailedVerify
    case loginItemActionEnable
    case loginItemActionDisable
    case loginItemFailedCheck

    // SlotActionDispatcher & Launcher & Alert
    case dispatchAppNotFound
    case dispatchInvalidURL
    case dispatchBrowserMissing
    case dispatchFileNotFound
    case dispatchLockScreenFailed
    case dispatchSystemActionFailed
    case dispatchShortcutNotFound
    case dispatchShortcutFailed
    case dispatchOpenFailed
    case launcherAlertTitle
    case launcherAlertOK
    case launcherSwitchBackFailed
    case launcherOpenURLFailed
    case launcherOpenFileFailed
    case launcherPmsetExitCode

    // WebURLValidator
    case urlEmpty
    case urlContainsWhitespace
    case urlInvalidSchemeFormat
    case urlDisallowedScheme
    case urlIncompleteContent
    case urlInvalidWebAddress
    case urlInvalidAppLink
    case urlDisallowedPrefix
    case urlInvalidPrefixLink
    case urlUnsupportedPrefix
    case urlInvalidGeneric
    case urlInvalidExample

    // Trigger & HotKey
    case triggerKeyCodeFallback
    case triggerReservedSpace
    case triggerReservedTab
    case triggerDoubleTapTitle
    case triggerInvalidModifierCount
    case triggerTooManyModifiers
    case triggerModifierAsMainKey
    case triggerReservedRetry
    case triggerUnsupportedVersion
    case triggerDecodingError
    case triggerLegacyMultiModNotice
    case triggerLoadFailedNotice
    case triggerRegisterFallbackNotice
    case triggerHintDoubleOption
    case triggerHintDoubleCommand
    case triggerHintCombination
    case triggerRegisterError
    case triggerSaveError
    case triggerResetDefaultNotice
    case triggerSavedCombinationNotice
    case triggerResumeFailedNotice
    case hotKeyHandlerInstallFailed
    case hotKeyAlreadyTaken
    case hotKeySystemRejected

    // SettingsModel & SettingsWindowController
    case settingsOnlyAppBundle
    case settingsInvalidDuration
    case settingsNotSaved
    case settingsMissingConfigDir
    case settingsMissingTrigger

    // CustomIconImageStore
    case customIconFileNotFound
    case customIconFileTooLarge
    case customIconUnreadableImage
    case customIconWriteFailed

    // SystemActionRunner
    case shortcutScanTimedOut
    case shortcutScanFailed
    case shortcutScanStartFailed
    case actionTimedOut
    case lockScreenGuard
    case appearanceLoadFailed
    case appearanceUnsupported
    case audioNoDefaultOutput
    case audioMuteUnsupported
    case audioReadMuteFailed
    case audioWriteMuteFailed
    case processExitCode

    // Update & Status Presentation
    case statusTooltipRunning
    case statusTooltipUnavailable
    case statusTooltipUpdateFound
    case statusMenuUpdateItem
    case statusMenuQuitRing
    case updateVersionUnknown
    case updateCurrentVersionUnrecognized
    case updateNoReleasesReturned
    case updateClientHTTPError
    case updateClientNoData
    case updateClientDecodeFailed
    case updateClientInvalidURL
    case updateClientInvalidDigest
    case updateClientCancelled
    case updateNoStableRelease
    case updateMissingDigest
    case updateNoMatchingAsset
    case updateDownloadFailed
    case updateDigestMismatch
    case updateInvalidPackage
    case updateTargetNotWritable
    case updateInstallFailed
    case updateTargetChanged
    case updateProblemBundleID
    case updateProblemBundleIDNone
    case updateProblemVersionMismatch
    case updateProblemVersionUnrecognized
    case updateProblemArchMismatch
    case updateProblemNoExecutable
    case updateProblemMissingLicense
    case updateProblemSignatureFailed
    case updateProblemMinOS
    case updateTargetReplacedOnDisk
    case updateTargetUnreadableOnDisk
    case installerAlertTitle
    case installerMountFailed
    case installerImageUnreadable
    case installerAppCountMismatch
    case installerAppIsSymlink
    case installerCopyFromImageFailed
    case installerNotAppBundle
    case installerTargetIsSymlink
    case installerStageCreateFailed
    case installerStageCopyFailed
    case installerStageVerifyFailed
    case installerIdentityUnverified
    case installerBackupNameFailed
    case installerScriptPrepareFailed
    case installerScriptLaunchFailed
    case installerStillRunning
    case installerIncomplete
    case installerNoOutput

    // UpdateHelperScript
    case helperRollbackRestarted
    case helperRollbackManualOpen
    case helperRollbackUnconfirmed
    case helperRollbackUseDMG
    case helperNotReplaced
    case helperTargetChanged
    case helperStagedChanged
    case helperBackupFailed
    case helperSignatureFailed
    case helperLaunchFailed
    case helperNotRunning
    case helperCrashed
    case helperInstalled

    public var pair: LocalizedPair {
        switch self {
        case .configUnsupportedSchema:
            return LocalizedPair(zh: "配置版本 {0} 不受支持", en: "Configuration version {0} is not supported")
        case .configTooManySlots:
            return LocalizedPair(zh: "槽位数量 {0} 超过上限 {1}", en: "Slot count {0} exceeds maximum of {1}")
        case .configInvalidVisibleCount:
            return LocalizedPair(zh: "可见位置数 {0} 超出 {1}…{2}", en: "Visible slot count {0} is outside {1}…{2}")
        case .configDuplicateSlotID:
            return LocalizedPair(zh: "槽位 ID 重复：{0}", en: "Duplicate slot ID: {0}")
        case .configInvalidReference:
            return LocalizedPair(zh: "槽位动作无效：{0}", en: "Invalid slot action: {0}")
        case .configInvalidEntranceDuration:
            return LocalizedPair(zh: "圆环展开时长 {0} 毫秒超出 0…{1}", en: "Animation duration {0} ms is outside 0…{1}")
        case .configDecodingError:
            return LocalizedPair(zh: "配置无法解析：{0}", en: "Could not parse configuration: {0}")
        case .configEmptyFolderName:
            return LocalizedPair(zh: "文件夹名称为空", en: "Folder name is empty")
        case .configFolderTooManyItems:
            return LocalizedPair(zh: "文件夹项目数量不能超过 {0} 项", en: "Folder cannot exceed {0} items")
        case .configEmptyAppPath:
            return LocalizedPair(zh: "路径为空", en: "Application path is empty")
        case .configEmptyAppName:
            return LocalizedPair(zh: "名称为空", en: "Application name is empty")
        case .configEmptyWebName:
            return LocalizedPair(zh: "网址名称为空", en: "Website display name is empty")
        case .configInvalidBrowser:
            return LocalizedPair(zh: "指定浏览器无效", en: "Preferred browser is invalid")
        case .configEmptyFilePath:
            return LocalizedPair(zh: "文件路径为空", en: "File path is empty")
        case .configEmptyFileName:
            return LocalizedPair(zh: "文件名称为空", en: "File display name is empty")
        case .configEmptyShortcutName:
            return LocalizedPair(zh: "快捷指令名称为空", en: "Shortcut name is empty")
        case .configEmptyShortcutDisplayName:
            return LocalizedPair(zh: "快捷指令显示名称为空", en: "Shortcut display name is empty")
        case .configEmptyCustomSymbol:
            return LocalizedPair(zh: "自定义图标符号名称为空", en: "Custom symbol name is empty")
        case .configInvalidCustomImageFileName:
            return LocalizedPair(zh: "自定义图标文件名无效", en: "Invalid custom icon file name")

        case .processLaunchFailed:
            return LocalizedPair(zh: "无法启动子进程：{0}", en: "Failed to start process: {0}")
        case .processTimedOut:
            return LocalizedPair(zh: "子进程超时，已终止{0}", en: "Process timed out and was terminated{0}")
        case .processCancelled:
            return LocalizedPair(zh: "子进程已取消{0}", en: "Process was cancelled{0}")
        case .processUnresponsive:
            return LocalizedPair(zh: "子进程没有响应终止信号{0}", en: "Process did not respond to termination signal{0}")
        case .suffixWithDetail:
            return LocalizedPair(zh: "：{0}", en: ": {0}")

        case .folderEditNotEditing:
            return LocalizedPair(zh: "当前未处于编辑状态", en: "Not currently editing an item")
        case .folderEditMissingItem:
            return LocalizedPair(zh: "要编辑的项目已不存在", en: "The item being edited no longer exists")
        case .folderEditInvalidURL:
            return LocalizedPair(zh: "请输入有效网址", en: "Please enter a valid URL")
        case .folderEditMissingDisplayName:
            return LocalizedPair(zh: "请填写显示名称", en: "Please enter a display name")
        case .folderEditMissingFile:
            return LocalizedPair(zh: "请先选择文件或文件夹", en: "Please choose a file or folder first")
        case .folderEditMissingShortcut:
            return LocalizedPair(zh: "请先选择快捷指令", en: "Please choose a shortcut first")

        case .loginItemRequiresApproval:
            return LocalizedPair(zh: "已在系统登录项登记，请在「系统设置 → 通用 → 登录项与扩展」中允许 Ring 后才会开机自启动。", en: "Registered as a login item. Allow Ring in System Settings → General → Login Items & Extensions to start at login.")
        case .loginItemInvalidBundle:
            return LocalizedPair(zh: "当前运行路径未被系统识别为可登记的应用包，请从 Ring.app 运行后再开启。", en: "The current executable is not recognized as an app bundle. Launch from Ring.app to enable Login Items.")
        case .loginItemEnableFailedVerify:
            return LocalizedPair(zh: "系统未启用开机自启动，请前往「系统设置 → 通用 → 登录项与扩展」检查。", en: "Could not enable Launch at Login. Check System Settings → General → Login Items & Extensions.")
        case .loginItemDisableFailedVerify:
            return LocalizedPair(zh: "系统未关闭开机自启动，请前往「系统设置 → 通用 → 登录项与扩展」检查。", en: "Could not disable Launch at Login. Check System Settings → General → Login Items & Extensions.")
        case .loginItemActionEnable:
            return LocalizedPair(zh: "无法开启开机自启动", en: "Could not enable Launch at Login")
        case .loginItemActionDisable:
            return LocalizedPair(zh: "无法关闭开机自启动", en: "Could not disable Launch at Login")
        case .loginItemFailedCheck:
            return LocalizedPair(zh: "{0}，请前往「系统设置 → 通用 → 登录项与扩展」检查。", en: "{0}. Check System Settings → General → Login Items & Extensions.")

        case .dispatchAppNotFound:
            return LocalizedPair(zh: "应用不存在或不可读：{0}", en: "Application not found or unreadable: {0}")
        case .dispatchInvalidURL:
            return LocalizedPair(zh: "网址无效，无法打开：{0}", en: "Invalid URL, cannot open: {0}")
        case .dispatchBrowserMissing:
            return LocalizedPair(zh: "指定的浏览器「{0}」不存在或可能已卸载，请在设置中改用系统默认浏览器。", en: "Selected browser \"{0}\" was not found. Switch to the system default browser in Settings.")
        case .dispatchFileNotFound:
            return LocalizedPair(zh: "目标文件或文件夹不存在：{0}", en: "File or folder not found: {0}")
        case .dispatchLockScreenFailed:
            return LocalizedPair(zh: "锁定屏幕失败：{0}", en: "Failed to lock screen: {0}")
        case .dispatchSystemActionFailed:
            return LocalizedPair(zh: "{0}失败：{1}", en: "{0} failed: {1}")
        case .dispatchShortcutNotFound:
            return LocalizedPair(zh: "未找到快捷指令「{0}」，可能已被删除或重命名。", en: "Shortcut \"{0}\" was not found. It may have been deleted or renamed.")
        case .dispatchShortcutFailed:
            return LocalizedPair(zh: "快捷指令「{0}」运行失败：{1}", en: "Shortcut \"{0}\" failed: {1}")
        case .dispatchOpenFailed:
            return LocalizedPair(zh: "执行失败：{0}", en: "Action failed: {0}")
        case .launcherAlertTitle:
            return LocalizedPair(zh: "无法执行操作", en: "Action Failed")
        case .launcherAlertOK:
            return LocalizedPair(zh: "好", en: "OK")
        case .launcherSwitchBackFailed:
            return LocalizedPair(zh: "无法切回 {0}", en: "Could not switch back to {0}")
        case .launcherOpenURLFailed:
            return LocalizedPair(zh: "系统未能打开链接：{0}", en: "macOS could not open link: {0}")
        case .launcherOpenFileFailed:
            return LocalizedPair(zh: "系统未能打开：{0}", en: "macOS could not open: {0}")
        case .launcherPmsetExitCode:
            return LocalizedPair(zh: "pmset 退出码 {0}", en: "pmset exited with status {0}")

        case .urlEmpty:
            return LocalizedPair(zh: "请输入网址", en: "Please enter a URL")
        case .urlContainsWhitespace:
            return LocalizedPair(zh: "网址不能包含空格", en: "URL cannot contain spaces")
        case .urlInvalidSchemeFormat:
            return LocalizedPair(zh: "网址协议格式无效", en: "Invalid URL scheme format")
        case .urlDisallowedScheme:
            return LocalizedPair(zh: "出于安全考虑，不支持 {0}: 协议", en: "For security reasons, {0}: scheme is not supported")
        case .urlIncompleteContent:
            return LocalizedPair(zh: "请输入完整的网址内容", en: "Please enter a complete URL")
        case .urlInvalidWebAddress:
            return LocalizedPair(zh: "请输入有效的网页地址", en: "Please enter a valid web address")
        case .urlInvalidAppLink:
            return LocalizedPair(zh: "请输入有效的应用链接", en: "Please enter a valid app URL")
        case .urlDisallowedPrefix:
            return LocalizedPair(zh: "出于安全考虑，不支持 {0}: 协议", en: "For security reasons, {0}: scheme is not supported")
        case .urlInvalidPrefixLink:
            return LocalizedPair(zh: "请输入有效的 {0}: 链接", en: "Please enter a valid {0}: link")
        case .urlUnsupportedPrefix:
            return LocalizedPair(zh: "不支持或格式不完整的协议：{0}:", en: "Unsupported or incomplete scheme: {0}:")
        case .urlInvalidGeneric:
            return LocalizedPair(zh: "请输入有效的网址", en: "Please enter a valid URL")
        case .urlInvalidExample:
            return LocalizedPair(zh: "请输入有效的网址，例如 github.com", en: "Please enter a valid URL, e.g. github.com")

        case .triggerKeyCodeFallback:
            return LocalizedPair(zh: "键码 {0}", en: "Key {0}")
        case .triggerReservedSpace:
            return LocalizedPair(zh: "⌘Space 与 ⌃Space 由系统占用（聚焦搜索、切换输入法）", en: "⌘Space and ⌃Space are reserved by macOS (Spotlight and input source switching)")
        case .triggerReservedTab:
            return LocalizedPair(zh: "⌘Tab 由系统占用（切换应用）", en: "⌘Tab is reserved by macOS (app switcher)")
        case .triggerDoubleTapTitle:
            return LocalizedPair(zh: "双击 {0}", en: "Double {0}")
        case .triggerInvalidModifierCount:
            return LocalizedPair(zh: "组合键需包含 Command、Control、Option 或 Shift 中的一个，并加一个普通键", en: "Shortcut must include one modifier (Command, Control, Option, or Shift) plus a regular key")
        case .triggerTooManyModifiers:
            return LocalizedPair(zh: "组合键只能有一个修饰键（Command、Control、Option 或 Shift 中的一个）加一个普通键；旧的多修饰键组合请重新录制", en: "Shortcut allows only one modifier (Command, Control, Option, or Shift) plus a regular key; please re-record multi-modifier shortcuts")
        case .triggerModifierAsMainKey:
            return LocalizedPair(zh: "修饰键 {0} 不能单独作为组合键的主键", en: "Modifier {0} cannot be used as the main key")
        case .triggerReservedRetry:
            return LocalizedPair(zh: "{0}，请换一个组合", en: "{0}; please choose another shortcut")
        case .triggerUnsupportedVersion:
            return LocalizedPair(zh: "触发配置版本 {0} 不受支持", en: "Trigger configuration version {0} is not supported")
        case .triggerDecodingError:
            return LocalizedPair(zh: "触发配置无法解析：{0}", en: "Could not parse trigger configuration: {0}")
        case .triggerLegacyMultiModNotice:
            return LocalizedPair(zh: "上次保存的组合键包含多个修饰键。现在只支持一个修饰键（Command、Control、Option 或 Shift）加一个普通键：本次使用双击 Option，原文件未改动，请在「触发与手势」里重新录制。", en: "The previously saved shortcut used multiple modifiers. Only one modifier plus a regular key is supported now. Using Double-Tap Option for this session without altering the file; re-record in Triggers.")
        case .triggerLoadFailedNotice:
            return LocalizedPair(zh: "trigger.json 无法读取，本次使用双击 Option，原文件未改动。（{0}）", en: "Could not read trigger.json; using Double-Tap Option for this session without altering the file. ({0})")
        case .triggerRegisterFallbackNotice:
            return LocalizedPair(zh: "{0} 本次无法注册：{1}。已临时改回双击 Option，设置里的选择保持不变。", en: "Could not register {0}: {1}. Temporarily using Double-Tap Option while keeping your saved preference.")
        case .triggerHintDoubleOption:
            return LocalizedPair(zh: "连续按两次同一侧 Option 打开环形；第二下按住时移动指针选择，松开启动。", en: "Tap the same Option key twice to open Ring; hold on the second tap, aim, and release to launch.")
        case .triggerHintDoubleCommand:
            return LocalizedPair(zh: "连续按两次同一侧 Command 打开环形；第二下按住时移动指针选择，松开启动。", en: "Tap the same Command key twice to open Ring; hold on the second tap, aim, and release to launch.")
        case .triggerHintCombination:
            return LocalizedPair(zh: "按住 {0} 打开环形；移动指针选择，先松开任意一个键启动。", en: "Hold {0} to open Ring; move the pointer and release either key to launch.")
        case .triggerRegisterError:
            return LocalizedPair(zh: "{0} 无法注册：{1}", en: "Could not register {0}: {1}")
        case .triggerSaveError:
            return LocalizedPair(zh: "未保存：{0}", en: "Not saved: {0}")
        case .triggerResetDefaultNotice:
            return LocalizedPair(zh: "已恢复默认：双击 Option。", en: "Restored default: Double-Tap Option.")
        case .triggerSavedCombinationNotice:
            return LocalizedPair(zh: "已改为 {0}，可能占用其他应用里的同一组合；按住试试。", en: "Changed to {0}. May conflict with apps using the same shortcut; press and hold to test.")
        case .triggerResumeFailedNotice:
            return LocalizedPair(zh: "{0} 本次无法恢复：{1}。已临时改用双击 Option，保存的选择未变。", en: "Could not restore {0}: {1}. Temporarily using Double-Tap Option while keeping your saved preference.")
        case .hotKeyHandlerInstallFailed:
            return LocalizedPair(zh: "无法安装热键回调（{0}）", en: "Could not install hotkey handler ({0})")
        case .hotKeyAlreadyTaken:
            return LocalizedPair(zh: "该组合已被另一个应用或系统注册（{0}）", en: "Shortcut is already registered by macOS or another app ({0})")
        case .hotKeySystemRejected:
            return LocalizedPair(zh: "系统没有接受这个组合（OSStatus {0}）", en: "System rejected this shortcut (OSStatus {0})")

        case .settingsOnlyAppBundle:
            return LocalizedPair(zh: "仅支持 .app 应用包", en: "Only .app application bundles are supported")
        case .settingsInvalidDuration:
            return LocalizedPair(zh: "展开时长需为 0…2000 之间的整数毫秒，已恢复为 {0}", en: "Duration must be a whole number between 0 and 2000 ms; restored to {0}")
        case .settingsNotSaved:
            return LocalizedPair(zh: "未保存：{0}", en: "Not saved: {0}")
        case .settingsMissingConfigDir:
            return LocalizedPair(zh: "配置目录未就绪，无法打开设置。请重启 Ring。", en: "Configuration folder is not ready. Please relaunch Ring.")
        case .settingsMissingTrigger:
            return LocalizedPair(zh: "触发设置未就绪，无法打开设置。请重启 Ring。", en: "Trigger settings are not ready. Please relaunch Ring.")

        case .customIconFileNotFound:
            return LocalizedPair(zh: "未找到所选图片文件", en: "Selected image file was not found")
        case .customIconFileTooLarge:
            return LocalizedPair(zh: "图片文件过大，请选择不超过 {0} MB 的图片", en: "Image file is too large; choose one up to {0} MB")
        case .customIconUnreadableImage:
            return LocalizedPair(zh: "无法读取或解析该图片格式", en: "Unable to read or decode this image format")
        case .customIconWriteFailed:
            return LocalizedPair(zh: "保存自定义图标失败，请重试", en: "Failed to save custom icon; please try again")

        case .shortcutScanTimedOut:
            return LocalizedPair(zh: "读取本机快捷指令超时，请稍后重试", en: "Timed out scanning Shortcuts; please try again")
        case .shortcutScanFailed:
            return LocalizedPair(zh: "读取本机快捷指令失败：{0}", en: "Failed to scan Shortcuts: {0}")
        case .shortcutScanStartFailed:
            return LocalizedPair(zh: "无法启动快捷指令扫描：{0}", en: "Could not start Shortcuts scan: {0}")
        case .actionTimedOut:
            return LocalizedPair(zh: "执行超时", en: "Timed out")
        case .lockScreenGuard:
            return LocalizedPair(zh: "锁定屏幕须通过 ScreenLocking 派发", en: "Lock Screen must be dispatched through ScreenLocking")
        case .appearanceLoadFailed:
            return LocalizedPair(zh: "无法加载系统外观框架", en: "Could not load system appearance framework")
        case .appearanceUnsupported:
            return LocalizedPair(zh: "当前系统不支持免权限切换外观", en: "Permission-free appearance toggle is not supported on this system")
        case .audioNoDefaultOutput:
            return LocalizedPair(zh: "未找到可用的默认音频输出设备", en: "No default audio output device found")
        case .audioMuteUnsupported:
            return LocalizedPair(zh: "当前默认音频输出设备不支持软件静音切换", en: "The default audio output device does not support mute toggling")
        case .audioReadMuteFailed:
            return LocalizedPair(zh: "无法读取当前静音状态（错误码 {0}）", en: "Could not read mute state (error {0})")
        case .audioWriteMuteFailed:
            return LocalizedPair(zh: "写入静音状态失败", en: "Failed to update mute state")
        case .processExitCode:
            return LocalizedPair(zh: "退出码 {0}", en: "Exit code {0}")

        case .statusTooltipRunning:
            return LocalizedPair(zh: "Ring：{0} 监听运行中", en: "Ring: {0} listener active")
        case .statusTooltipUnavailable:
            return LocalizedPair(zh: "Ring：{0} 监听不可用", en: "Ring: {0} listener unavailable")
        case .statusTooltipUpdateFound:
            return LocalizedPair(zh: "发现新版本 v{0}", en: "Update available: v{0}")
        case .statusMenuUpdateItem:
            return LocalizedPair(zh: "发现新版本 v{0}…", en: "Update Available v{0}…")
        case .statusMenuQuitRing:
            return LocalizedPair(zh: "退出 Ring", en: "Quit Ring")
        case .updateVersionUnknown:
            return LocalizedPair(zh: "未知", en: "Unknown")
        case .updateCurrentVersionUnrecognized:
            return LocalizedPair(zh: "当前版本号无法识别（{0}），已停止检查", en: "Unrecognized current version ({0}); update check stopped")
        case .updateNoReleasesReturned:
            return LocalizedPair(zh: "GitHub 未返回版本列表", en: "GitHub returned no releases")
        case .updateClientHTTPError:
            return LocalizedPair(zh: "GitHub 返回 HTTP {0}", en: "GitHub returned HTTP {0}")
        case .updateClientNoData:
            return LocalizedPair(zh: "没有收到数据", en: "No data received")
        case .updateClientDecodeFailed:
            return LocalizedPair(zh: "Release 数据无法解析：{0}", en: "Could not parse release metadata: {0}")
        case .updateClientInvalidURL:
            return LocalizedPair(zh: "下载地址无效", en: "Invalid download URL")
        case .updateClientInvalidDigest:
            return LocalizedPair(zh: "发布摘要无法识别", en: "Unrecognized release digest")
        case .updateClientCancelled:
            return LocalizedPair(zh: "已取消", en: "Cancelled")
        case .updateNoStableRelease:
            return LocalizedPair(zh: "没有可用的正式版本", en: "No stable release available")
        case .updateMissingDigest:
            return LocalizedPair(zh: "{0} 的下载文件没有官方摘要，无法校验，已停止", en: "Download for {0} has no official checksum; verification stopped")
        case .updateNoMatchingAsset:
            return LocalizedPair(zh: "{0} 没有适合这台 Mac 的安装包", en: "No package in {0} matches this Mac")
        case .updateDownloadFailed:
            return LocalizedPair(zh: "下载失败：{0}", en: "Download failed: {0}")
        case .updateDigestMismatch:
            return LocalizedPair(zh: "下载文件校验不通过（期望 {0}，实际 {1}）", en: "Download checksum mismatch (expected {0}, got {1})")
        case .updateInvalidPackage:
            return LocalizedPair(zh: "安装包不符合要求：{0}", en: "Invalid package: {0}")
        case .updateTargetNotWritable:
            return LocalizedPair(zh: "没有权限写入 {0}，请用 DMG 手动安装到该位置", en: "No write permission for {0}; install manually from the DMG")
        case .updateInstallFailed:
            return LocalizedPair(zh: "安装失败：{0}", en: "Installation failed: {0}")
        case .updateTargetChanged:
            return LocalizedPair(zh: "要替换的 Ring.app 与正在运行的不是同一份：{0}", en: "Ring.app on disk differs from the running copy: {0}")
        case .updateProblemBundleID:
            return LocalizedPair(zh: "包标识是 {0}，不是 {1}", en: "Bundle identifier is {0}, expected {1}")
        case .updateProblemBundleIDNone:
            return LocalizedPair(zh: "无", en: "none")
        case .updateProblemVersionMismatch:
            return LocalizedPair(zh: "包内版本 {0} 与发布版本 {1} 不一致", en: "Bundle version {0} does not match release {1}")
        case .updateProblemVersionUnrecognized:
            return LocalizedPair(zh: "包内版本号无法识别", en: "Unrecognized bundle version")
        case .updateProblemArchMismatch:
            return LocalizedPair(zh: "包的架构 {0} 不含 {1}", en: "Package architectures {0} do not include {1}")
        case .updateProblemNoExecutable:
            return LocalizedPair(zh: "包内没有主可执行文件", en: "Bundle has no main executable")
        case .updateProblemMissingLicense:
            return LocalizedPair(zh: "包内缺少 LICENSE", en: "Bundle is missing LICENSE")
        case .updateProblemSignatureFailed:
            return LocalizedPair(zh: "包的签名自检没有通过", en: "Bundle failed signature verification")
        case .updateProblemMinOS:
            return LocalizedPair(zh: "这个版本要求 macOS {0}，当前是 {1}", en: "Requires macOS {0} (running {1})")
        case .updateTargetReplacedOnDisk:
            return LocalizedPair(zh: "它在这次启动后被替换或重建过，不是正在运行的这一份。请退出 Ring，重新打开后再更新。", en: "Ring.app was replaced or rebuilt after launch. Quit and relaunch Ring before updating.")
        case .updateTargetUnreadableOnDisk:
            return LocalizedPair(zh: "读不到磁盘上的 Ring.app，无法确认要替换的是同一份。请退出 Ring，重新打开后再更新。", en: "Could not read Ring.app on disk. Quit and relaunch Ring before updating.")
        case .installerAlertTitle:
            return LocalizedPair(zh: "Ring 更新未完成", en: "Ring Update Incomplete")
        case .installerMountFailed:
            return LocalizedPair(zh: "镜像无法挂载：{0}", en: "Could not mount disk image: {0}")
        case .installerImageUnreadable:
            return LocalizedPair(zh: "镜像内容无法读取", en: "Could not read disk image contents")
        case .installerAppCountMismatch:
            return LocalizedPair(zh: "镜像里应当只有一个 Ring.app，实际 {0} 个", en: "Expected 1 Ring.app in image, found {0}")
        case .installerAppIsSymlink:
            return LocalizedPair(zh: "镜像里的 app 是符号链接", en: "The app inside the image is a symlink")
        case .installerCopyFromImageFailed:
            return LocalizedPair(zh: "无法把 app 从镜像复制出来：{0}", en: "Could not copy app from image: {0}")
        case .installerNotAppBundle:
            return LocalizedPair(zh: "目标不是 .app：{0}", en: "Target is not a .app bundle: {0}")
        case .installerTargetIsSymlink:
            return LocalizedPair(zh: "目标是符号链接：{0}", en: "Target is a symlink: {0}")
        case .installerStageCreateFailed:
            return LocalizedPair(zh: "无法在目标目录旁创建暂存目录：{0}", en: "Could not create staging directory: {0}")
        case .installerStageCopyFailed:
            return LocalizedPair(zh: "无法把新版本复制到目标目录旁：{0}", en: "Could not stage new version: {0}")
        case .installerStageVerifyFailed:
            return LocalizedPair(zh: "暂存的新版本签名自检没有通过：{0}", en: "Staged bundle failed signature verification: {0}")
        case .installerIdentityUnverified:
            return LocalizedPair(zh: "无法确认要替换的文件身份，已停止", en: "Could not verify target app identity; update stopped")
        case .installerBackupNameFailed:
            return LocalizedPair(zh: "无法为旧版本找到可用的备份名：{0}", en: "Could not allocate backup path: {0}")
        case .installerScriptPrepareFailed:
            return LocalizedPair(zh: "无法准备安装脚本：{0}", en: "Could not prepare installer script: {0}")
        case .installerScriptLaunchFailed:
            return LocalizedPair(zh: "无法启动安装脚本：{0}", en: "Could not launch installer script: {0}")
        case .installerStillRunning:
            return LocalizedPair(zh: "Ring 还在运行，没有替换；旧版本原样保留", en: "Ring is still running; existing version kept intact")
        case .installerIncomplete:
            return LocalizedPair(zh: "安装没有完成：{0}", en: "Installation did not complete: {0}")
        case .installerNoOutput:
            return LocalizedPair(zh: "（没有输出）", en: "(no output)")

        case .helperRollbackRestarted:
            return LocalizedPair(zh: "已恢复并重新启动了旧版本", en: "Previous version restored and relaunched")
        case .helperRollbackManualOpen:
            return LocalizedPair(zh: "已恢复旧版本，但没能重新启动，请手动打开 Ring", en: "Previous version restored, but could not relaunch; please open Ring manually")
        case .helperRollbackUnconfirmed:
            return LocalizedPair(zh: "已恢复旧版本，但没能确认它启动成功，请手动打开 Ring", en: "Previous version restored, but launch could not be confirmed; please open Ring manually")
        case .helperRollbackUseDMG:
            return LocalizedPair(zh: "无法恢复旧版本，请用 DMG 手动重新安装", en: "Could not restore previous version; please reinstall manually from DMG")
        case .helperNotReplaced:
            return LocalizedPair(zh: "Ring 还在运行，更新没有替换；旧版本原样保留", en: "Ring is still running; existing version kept intact")
        case .helperTargetChanged:
            return LocalizedPair(zh: "磁盘上的 Ring.app 在这期间被替换或改动，没有安装；请退出后重新打开 Ring 再试", en: "Ring.app on disk changed during update; relaunch Ring and try again")
        case .helperStagedChanged:
            return LocalizedPair(zh: "暂存的新版本在安装前发生了变化，没有替换；旧版本原样保留", en: "Staged version changed before installation; existing version kept intact")
        case .helperBackupFailed:
            return LocalizedPair(zh: "无法备份旧版本，未做任何替换；旧版本原样保留", en: "Could not back up previous version; existing version kept intact")
        case .helperSignatureFailed:
            return LocalizedPair(zh: "新版本装入后签名校验没通过", en: "New version failed signature verification")
        case .helperLaunchFailed:
            return LocalizedPair(zh: "新版本没能启动（状态 {0}）", en: "New version failed to launch (status {0})")
        case .helperNotRunning:
            return LocalizedPair(zh: "新版本启动后没有出现进程", en: "New version process did not appear")
        case .helperCrashed:
            return LocalizedPair(zh: "新版本启动后很快退出", en: "New version exited shortly after launch")
        case .helperInstalled:
            return LocalizedPair(zh: "已更新并启动新版本", en: "Updated and launched the new version")
        }
    }
}
