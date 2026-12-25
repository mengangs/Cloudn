// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

func l10n(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: nil, table: nil)
}
