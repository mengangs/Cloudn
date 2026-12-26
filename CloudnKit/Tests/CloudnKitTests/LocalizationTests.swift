// Cloudn · SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import XCTest
@testable import CloudnKit

final class LocalizationTests: XCTestCase {
    func testExplicitAndSystemLanguageResolution() {
        XCTAssertEqual(AppLanguage.english.resolved(preferredLanguages: ["zh-CN"]), .english)
        XCTAssertEqual(AppLanguage.simplifiedChinese.resolved(preferredLanguages: ["en-US"]), .simplifiedChinese)
        for language in ["zh-Hans-CN", "zh_CN", "zh-SG"] {
            XCTAssertEqual(AppLanguage.system.resolved(preferredLanguages: [language]), .simplifiedChinese)
        }
        for language in ["en-GB", "fr-FR", "zh-Hant", "zh-TW", "zh-HK"] {
            XCTAssertEqual(AppLanguage.system.resolved(preferredLanguages: [language]), .english)
        }
        XCTAssertEqual(AppLanguage.system.resolved(preferredLanguages: []), .english)
    }

    func testPreferencePersistsAcrossManagerInstances() throws {
        let suite = "localization-tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(LanguageManager(defaults: defaults).selection, .system)
        for language in [AppLanguage.english, .simplifiedChinese, .system] {
            LanguageManager(defaults: defaults).selection = language
            let reloaded = try XCTUnwrap(UserDefaults(suiteName: suite))
            XCTAssertEqual(LanguageManager(defaults: reloaded).selection, language)
        }
        defaults.set("unknown", forKey: "cloudn.appLanguage")
        XCTAssertEqual(LanguageManager(defaults: defaults).selection, .system)
    }

    func testNativeTablesAndInterpolatedFallback() {
        let key = "HTTP %1$@：文件不存在或直链已过期"
        let en = CloudnLocalization.text(key, in: .module, language: .english, arguments: ["404"])
        let zh = CloudnLocalization.text(key, in: .module, language: .simplifiedChinese, arguments: ["404"])
        XCTAssertTrue(en.hasPrefix("HTTP 404:"))
        XCTAssertFalse(en.contains("文件"))
        XCTAssertEqual(zh, "HTTP 404：文件不存在或直链已过期")
        XCTAssertEqual(CloudnLocalization.text("Missing %1$@", in: .module, language: .english, arguments: ["✓"]),
                       "Missing ✓")
    }

    func testDiagnosticTextRemainsAvailableForParserDecisions() {
        let error = CloudnError(coreMessage("检查更新失败：响应格式异常"))
        XCTAssertEqual(error.message, "检查更新失败：响应格式异常")
        XCTAssertEqual(error, CloudnError("检查更新失败：响应格式异常"))
    }
}
