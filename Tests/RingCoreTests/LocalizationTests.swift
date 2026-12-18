import Foundation
import Testing
@testable import RingCore

@Suite("Bilingual Localization")
struct LocalizationTests {
    @Test func appLanguageResolutionMatrix() {
        #expect(AppLanguage.zhHans.resolved(preferredLanguages: ["en-US"]) == .zhHans)
        #expect(AppLanguage.en.resolved(preferredLanguages: ["zh-Hans-CN"]) == .en)

        #expect(AppLanguage.system.resolved(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["zh-Hant-TW"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["ZH-cn"]) == .zhHans)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["en-US", "zh-Hans-CN"]) == .en)
        #expect(AppLanguage.system.resolved(preferredLanguages: ["ja-JP"]) == .en)
        #expect(AppLanguage.system.resolved(preferredLanguages: []) == .en)
    }

    @Test func appLanguageDisplayNamesKeepNativeAutonyms() {
        RingLocalization.withLanguage(.zhHans) {
            #expect(AppLanguage.system.displayName == "跟随系统")
            #expect(AppLanguage.zhHans.displayName == "简体中文")
            #expect(AppLanguage.en.displayName == "English")
        }

        RingLocalization.withLanguage(.en) {
            #expect(AppLanguage.system.displayName == "System")
            #expect(AppLanguage.zhHans.displayName == "简体中文")
            #expect(AppLanguage.en.displayName == "English")
        }
    }

    @Test func legacyConfigurationWithoutAppLanguageDecodesAsSystem() throws {
        let legacyJSON = """
        {
          "version": 1,
          "slots": []
        }
        """
        let decoded = try LauncherConfiguration.decoded(from: Data(legacyJSON.utf8))
        #expect(decoded.appLanguage == .system)

        for lang in AppLanguage.allCases {
            var config = LauncherConfiguration.empty()
            config.appLanguage = lang
            let roundTripped = try LauncherConfiguration.decoded(from: config.encoded())
            #expect(roundTripped.appLanguage == lang)
        }
    }

    @Test func allRegisteredStringsAreCompleteAndEnglishHasNoCJK() {
        let entries = RingLocalization.allRegisteredPairs
        #expect(entries.count > 150)

        let placeholderRegex = try! NSRegularExpression(pattern: "\\{\\d+\\}")
        for (id, pair) in entries {
            let trimmedZh = pair.zh.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedEn = pair.en.trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(!trimmedZh.isEmpty, "Empty zh copy for \(id)")
            #expect(!trimmedEn.isEmpty, "Empty en copy for \(id)")

            let hasCJKInEn = pair.en.unicodeScalars.contains { scalar in
                (0x4E00...0x9FFF).contains(scalar.value)
            }
            #expect(!hasCJKInEn, "Unexpected CJK characters in English copy for \(id): \(pair.en)")

            let zhRange = NSRange(pair.zh.startIndex..<pair.zh.endIndex, in: pair.zh)
            let enRange = NSRange(pair.en.startIndex..<pair.en.endIndex, in: pair.en)
            let zhPlaceholders = Set(placeholderRegex.matches(in: pair.zh, range: zhRange).compactMap {
                Range($0.range, in: pair.zh).map { String(pair.zh[$0]) }
            })
            let enPlaceholders = Set(placeholderRegex.matches(in: pair.en, range: enRange).compactMap {
                Range($0.range, in: pair.en).map { String(pair.en[$0]) }
            })
            #expect(zhPlaceholders == enPlaceholders, "Placeholder mismatch for \(id): zh=\(zhPlaceholders) en=\(enPlaceholders)")
        }
    }

    @Test func taskLocalWithLanguageIsConcurrencySafe() async {
        await withTaskGroup(of: Bool.self) { group in
            for iteration in 0..<20 {
                let target: ResolvedLanguage = (iteration % 2 == 0) ? .zhHans : .en
                group.addTask {
                    await RingLocalization.withLanguage(target) {
                        await Task.yield()
                        let expectedSection = target == .zhHans ? "通用设置" : "General"
                        let expectedAppearance = target == .zhHans ? "浅色" : "Light"
                        return SettingsSection.general.title == expectedSection
                            && AppearanceMode.light.displayName == expectedAppearance
                            && RingLocalization.current == target
                    }
                }
            }
            for await ok in group {
                #expect(ok)
            }
        }
    }

    @Test func coreEnumsErrorsAndPoliciesSwitchBetweenChineseAndEnglish() {
        RingLocalization.withLanguage(.en) {
            #expect(AppearanceMode.system.displayName == "System")
            #expect(AppearanceMode.dark.displayName == "Dark")
            #expect(RingSizePreset.compact.displayName == "Compact")
            #expect(RingSizePreset.standard.displayName == "Standard")
            #expect(RingSizePreset.spacious.displayName == "Spacious")
            #expect(SettingsSection.allCases.map(\.title) == ["Ring", "Triggers", "General", "About"])
            #expect(SystemActionKind.lockScreen.defaultDisplayName == "Lock Screen")
            #expect(CustomIconColor.blue.displayName == "Blue")
            #expect(CustomIconCatalog.symbols.first?.label == "Folder")
            #expect(RingCenter.text(for: .emptySlot) == RingCenterText(title: "Empty", action: "Click to cancel"))
            #expect(RingCenter.folderText(name: "Work", itemCount: 3) == RingCenterText(title: "Work", action: "3 items · Slide out"))
            #expect(RingCenter.subArcItemText(name: "Safari", mode: .holdToLaunch) == RingCenterText(title: "Safari", action: "Release to open"))
            #expect(PreviousAppTracker.centerReturnLabel(for: RunningAppIdentity(processIdentifier: 1, bundleIdentifier: nil, bundlePath: nil, displayName: "Xcode")) == "Back to Xcode")
            #expect(TriggerBinding.doubleTap(.option).shortTitle == "Double Option")
            #expect(WebURLValidator.validate("") == .invalid("Please enter a URL"))
            #expect(ConfigurationError.unsupportedSchema(99).description == "Configuration version 99 is not supported")
            #expect(UpdateFailure.noPublishedRelease.description == "No stable release available")
        }

        RingLocalization.withLanguage(.zhHans) {
            #expect(AppearanceMode.system.displayName == "跟随系统")
            #expect(RingSizePreset.standard.displayName == "标准")
            #expect(SettingsSection.allCases.map(\.title) == ["环形设置", "触发与手势", "通用设置", "关于"])
            #expect(SystemActionKind.lockScreen.defaultDisplayName == "锁定屏幕")
            #expect(CustomIconColor.blue.displayName == "蓝色")
            #expect(CustomIconCatalog.symbols.first?.label == "文件夹")
            #expect(RingCenter.text(for: .emptySlot) == RingCenterText(title: "空位", action: "点击取消"))
            #expect(TriggerBinding.doubleTap(.option).shortTitle == "双击 Option")
            #expect(WebURLValidator.validate("") == .invalid("请输入网址"))
        }
    }

    @Test func releaseSummaryAndHelperScriptRespectLanguage() {
        let bilingualNotes = """
        ## 新增与改进

        - 新增中英双语支持。

        ## What's New & Improved

        - Added bilingual English and Chinese localization.
        """
        #expect(UpdateReminderPolicy.extractReleaseSummary(from: bilingualNotes, language: .zhHans) == "- 新增中英双语支持。")
        #expect(UpdateReminderPolicy.extractReleaseSummary(from: bilingualNotes, language: .en) == "- Added bilingual English and Chinese localization.")

        let zhScript = UpdateHelperScript.script(language: .zhHans)
        let enScript = UpdateHelperScript.script(language: .en)
        #expect(zhScript.contains("已更新并启动新版本"))
        #expect(enScript.contains("Updated and launched the new version"))
        #expect(!enScript.contains("已更新并启动新版本"))
    }

    @Test func aboutOpenGitHubCopyRespectsLanguage() {
        RingLocalization.withLanguage(.zhHans) {
            #expect(RingLocalization.text(.aboutOpenGitHub) == "访问 GitHub 仓库")
        }
        RingLocalization.withLanguage(.en) {
            #expect(RingLocalization.text(.aboutOpenGitHub) == "Open GitHub Repository")
        }
    }
}
