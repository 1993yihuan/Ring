import Combine
import Foundation
import RingCore

/// Drives instant SwiftUI and AppKit localization updates across `RingApp` when the user
/// changes `LauncherConfiguration.appLanguage` or when macOS system locale changes in `.system` mode.
@MainActor
final class AppLocalization: ObservableObject {
    static let shared = AppLocalization()

    @Published private(set) var appLanguage: AppLanguage
    @Published private(set) var resolvedLanguage: ResolvedLanguage

    var onResolvedLanguageChange: ((ResolvedLanguage) -> Void)?

    private let preferredLanguagesProvider: () -> [String]
    private var localeCancellable: AnyCancellable?

    init(initialLanguage: AppLanguage = .system,
         initialResolvedLanguage: ResolvedLanguage = RingLocalization.current,
         preferredLanguagesProvider: @escaping () -> [String] = { Locale.preferredLanguages },
         notificationCenter: NotificationCenter = .default) {
        self.appLanguage = initialLanguage
        self.resolvedLanguage = initialResolvedLanguage
        self.preferredLanguagesProvider = preferredLanguagesProvider
        self.localeCancellable = notificationCenter
            .publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .sink { [weak self] _ in
                if Thread.isMainThread {
                    MainActor.assumeIsolated {
                        self?.refreshSystemLanguageIfNeeded()
                    }
                } else {
                    Task { @MainActor [weak self] in
                        self?.refreshSystemLanguageIfNeeded()
                    }
                }
            }
    }

    func apply(appLanguage newLanguage: AppLanguage) {
        let nextResolved = newLanguage.resolved(preferredLanguages: preferredLanguagesProvider())
        let languageChanged = appLanguage != newLanguage
        let resolvedChanged = resolvedLanguage != nextResolved || RingLocalization.current != nextResolved

        RingLocalization.setProcessLanguage(nextResolved)
        if languageChanged {
            appLanguage = newLanguage
        }
        if resolvedLanguage != nextResolved {
            resolvedLanguage = nextResolved
        }
        if resolvedChanged {
            onResolvedLanguageChange?(nextResolved)
        }
    }

    func refreshSystemLanguageIfNeeded() {
        guard appLanguage == .system else { return }
        apply(appLanguage: .system)
    }
}
