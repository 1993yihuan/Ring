import Foundation

/// Compile-time paired Simplified Chinese and English copy for a single localizable entry.
public struct LocalizedPair: Sendable, Equatable {
    public let zh: String
    public let en: String

    public init(zh: String, en: String) {
        self.zh = zh
        self.en = en
    }

    public func resolve(_ language: ResolvedLanguage = RingLocalization.current) -> String {
        switch language {
        case .zhHans:
            return zh
        case .en:
            return en
        }
    }
}

public protocol RingLocalizableKey: CaseIterable, RawRepresentable, Sendable where RawValue == String {
    var pair: LocalizedPair { get }
}

private final class LockedLanguageStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var language: ResolvedLanguage = .zhHans

    func get() -> ResolvedLanguage {
        lock.lock()
        defer { lock.unlock() }
        return language
    }

    func set(_ newValue: ResolvedLanguage) {
        lock.lock()
        language = newValue
        lock.unlock()
    }
}

/// Thread-safe, bundle-free localization runtime.
///
/// Process-wide language defaults to `.zhHans` so unit tests run deterministically on both
/// Chinese macOS hosts and English CI runners, while `AppCoordinator` initializes it from
/// `LauncherConfiguration.appLanguage.resolved()` at startup. Parallel tests may override the
/// language locally via `withLanguage(_:operation:)` using `@TaskLocal` without races.
public enum RingLocalization {
    private static let processStorage = LockedLanguageStorage()

    @TaskLocal
    public static var scopedLanguage: ResolvedLanguage?

    public static var current: ResolvedLanguage {
        scopedLanguage ?? processStorage.get()
    }

    public static func setProcessLanguage(_ language: ResolvedLanguage) {
        processStorage.set(language)
    }

    public static func withLanguage<T>(_ language: ResolvedLanguage, operation: () throws -> T) rethrows -> T {
        try $scopedLanguage.withValue(language, operation: operation)
    }

    public static func withLanguage<T>(_ language: ResolvedLanguage, operation: () async throws -> T) async rethrows -> T {
        try await $scopedLanguage.withValue(language, operation: operation)
    }

    public static func text(_ key: RingCoreStringKey, language: ResolvedLanguage = RingLocalization.current) -> String {
        key.pair.resolve(language)
    }

    public static func text(_ key: RingSettingsStringKey, language: ResolvedLanguage = RingLocalization.current) -> String {
        key.pair.resolve(language)
    }

    public static func text(_ key: RingPickerStringKey, language: ResolvedLanguage = RingLocalization.current) -> String {
        key.pair.resolve(language)
    }

    public static func text(_ key: RingMessageStringKey, language: ResolvedLanguage = RingLocalization.current) -> String {
        key.pair.resolve(language)
    }

    public static func format(_ key: RingCoreStringKey, _ args: Any..., language: ResolvedLanguage = RingLocalization.current) -> String {
        applyArguments(key.pair.resolve(language), args)
    }

    public static func format(_ key: RingSettingsStringKey, _ args: Any..., language: ResolvedLanguage = RingLocalization.current) -> String {
        applyArguments(key.pair.resolve(language), args)
    }

    public static func format(_ key: RingPickerStringKey, _ args: Any..., language: ResolvedLanguage = RingLocalization.current) -> String {
        applyArguments(key.pair.resolve(language), args)
    }

    public static func format(_ key: RingMessageStringKey, _ args: Any..., language: ResolvedLanguage = RingLocalization.current) -> String {
        applyArguments(key.pair.resolve(language), args)
    }

    /// All registered localization entries across every module for exhaustive unit verification.
    public static var allRegisteredPairs: [(id: String, pair: LocalizedPair)] {
        var entries: [(id: String, pair: LocalizedPair)] = []
        entries.append(contentsOf: RingCoreStringKey.allCases.map { ("core.\($0.rawValue)", $0.pair) })
        entries.append(contentsOf: RingSettingsStringKey.allCases.map { ("settings.\($0.rawValue)", $0.pair) })
        entries.append(contentsOf: RingPickerStringKey.allCases.map { ("picker.\($0.rawValue)", $0.pair) })
        entries.append(contentsOf: RingMessageStringKey.allCases.map { ("message.\($0.rawValue)", $0.pair) })
        return entries
    }

    private static func applyArguments(_ template: String, _ args: [Any]) -> String {
        var result = template
        for (index, arg) in args.enumerated() {
            result = result.replacingOccurrences(of: "{\(index)}", with: String(describing: arg))
        }
        return result
    }
}
