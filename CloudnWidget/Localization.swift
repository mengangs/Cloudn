// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

extension DownloadActivityAttributes.ContentState {
    func l10n(_ key: String, _ arguments: String...) -> String {
        let localeIdentifier = language ?? Bundle.main.preferredLocalizations.first ?? "en"
        let bundle = Bundle.main.path(forResource: localeIdentifier, ofType: "lproj")
            .flatMap(Bundle.init(path:)) ?? .main
        let format = bundle.localizedString(forKey: key, value: nil, table: nil)
        guard !arguments.isEmpty else { return format }
        return String(format: format, locale: Locale(identifier: localeIdentifier), arguments: arguments.map { $0 as CVarArg })
    }
}
