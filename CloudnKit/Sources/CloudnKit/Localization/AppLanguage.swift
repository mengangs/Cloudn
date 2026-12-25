// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
#if os(iOS)
import Observation
#endif

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system, english = "en", simplifiedChinese = "zh-Hans"

    public var id: String { rawValue }

    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard self == .system else { return self }
        guard let preferred = preferredLanguages.first else { return .english }
        let components = preferred.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-")
        guard components.first == "zh" else { return .english }
        if components.contains("hans") { return .simplifiedChinese }
        if components.contains("hant") || !Set(components).isDisjoint(with: ["tw", "hk", "mo"]) { return .english }
        return .simplifiedChinese
    }
}

/// Preferences are shared by the app and its in-process Swift package.
#if os(iOS)
@Observable
#endif
public final class LanguageManager: @unchecked Sendable {
    public static let shared = LanguageManager()
    private static let preferenceKey = "cloudn.appLanguage"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var selection: AppLanguage {
        get {
            #if os(iOS)
            access(keyPath: \.selection)
            #endif
            return defaults.string(forKey: Self.preferenceKey).flatMap(AppLanguage.init(rawValue:)) ?? .system
        }
        set {
            #if os(iOS)
            withMutation(keyPath: \.selection) {
                defaults.set(newValue.rawValue, forKey: Self.preferenceKey)
            }
            #else
            defaults.set(newValue.rawValue, forKey: Self.preferenceKey)
            #endif
        }
    }

    public var language: AppLanguage { selection.resolved() }
    public var locale: Locale {
        let selected = selection
        let resolved = selected.resolved()
        if selected == .system,
           Locale.current.language.languageCode?.identifier == (resolved == .english ? "en" : "zh"),
           resolved == .english || Locale.current.language.script?.identifier != "Hant" {
            return .current
        }
        return Locale(identifier: resolved.rawValue)
    }
}

public enum CloudnLocalization {
    public static func text(_ key: String, in bundle: Bundle, language: AppLanguage, arguments: [String] = []) -> String {
        let language = language.resolved()
        let missing = "\u{FFFF}"
        let preferred = languageBundle(in: bundle, for: language)?.localizedString(forKey: key, value: missing, table: nil)
        let english = languageBundle(in: bundle, for: .english)?.localizedString(forKey: key, value: missing, table: nil)
        let format = [preferred, english].compactMap { $0 }.first { $0 != missing } ?? key
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: Locale(identifier: language.rawValue), arguments: arguments.map { $0 as CVarArg })
    }

    private static func languageBundle(in bundle: Bundle, for language: AppLanguage) -> Bundle? {
        let path = bundle.path(forResource: language.rawValue, ofType: "lproj")
            ?? bundle.path(forResource: language.rawValue.lowercased(), ofType: "lproj")
        return path.flatMap(Bundle.init(path:))
    }
}

/// The application opts into locale-aware messages. Other SwiftPM clients keep upstream defaults.
@usableFromInline
func coreText(_ key: String, _ arguments: String...) -> String {
    #if os(iOS)
    let language = LanguageManager.shared.language
    #else
    let language = AppLanguage.simplifiedChinese
    #endif
    return CloudnLocalization.text(key, in: .module, language: language, arguments: arguments)
}

// Keep diagnostic strings usable by existing parser logic while resolving UI text at display time.
struct CoreMessage: Sendable {
    let key: String
    let arguments: [String]

    var original: String { text(language: .simplifiedChinese) }
    var localized: String {
        #if os(iOS)
        return text(language: LanguageManager.shared.language)
        #else
        return original
        #endif
    }

    private func text(language: AppLanguage) -> String {
        CloudnLocalization.text(key, in: .module, language: language, arguments: arguments)
    }
}

func coreMessage(_ key: String, _ arguments: String...) -> CoreMessage {
    CoreMessage(key: key, arguments: arguments)
}
