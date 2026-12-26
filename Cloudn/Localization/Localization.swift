// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
import CloudnKit
import Foundation

func l10n(_ key: String, _ arguments: String...) -> String {
    CloudnLocalization.text(key, in: .main, language: LanguageManager.shared.language, arguments: arguments)
}

extension AppLanguage {
    var displayName: String {
        switch self {
        case .system: l10n(l10n("系统默认"))
        case .english: "English"
        case .simplifiedChinese: l10n("简体中文") // Native language name in every locale.
        }
    }
}

extension SharePlatform {
    var localizedName: String { l10n(displayName) }
}

extension VideoPlatform {
    var localizedName: String { l10n(displayName) }
}

extension AccountKind {
    var localizedName: String { l10n(displayName) }
}

var appLocale: Locale { LanguageManager.shared.locale }

func l10nCount(_ count: Int, one: String, other: String) -> String {
    let language = LanguageManager.shared.language
    let key = language == .english && count == 1 ? one : other
    let number = count.formatted(.number.locale(appLocale))
    return CloudnLocalization.text(key, in: .main, language: language, arguments: [number])
}
