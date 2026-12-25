# Localization

Settings → Appearance → Language offers System Default (`system`), English (`en`), and Simplified Chinese (`zh-Hans`). Cloudn stores the selection in standard UserDefaults under `cloudn.appLanguage`. Selecting a language updates the SwiftUI locale and invalidates views that read the observable language selection. The app keeps the existing root view identity, tab selection, and navigation stacks. System Default uses the first preferred language, recognizes Simplified Chinese and applicable Chinese regional variants, and otherwise uses English.

Each target has paired Apple `.strings` tables. Xcode includes the app, share and widget tables through their synchronized project groups. SwiftPM includes CloudnKit tables in its resource bundle, with the package's original Chinese defaults available to non-iOS clients. App strings resolve through `l10n`. CloudnKit uses `coreText` for presentation and `coreMessage` where an error also retains upstream diagnostics for parser decisions. The main target includes localized InfoPlist strings for Photos authorization and the document type. No additional runtime package is required.

Most migrated keys use the original Chinese string so changes can be traced to upstream. Positional formats such as `%1$@` allow a sentence to reorder interpolated arguments. Use `%%` for a literal percent in a formatted entry. Format dates using the app's locale. Use count-neutral labels when space is tight and locale-aware count forms when the wording varies by count. The Settings retry count demonstrates separate singular and plural entries with locale-formatted numbers.

## Updating translations

1. Find the view or error and identify the table for its target.
2. Edit the English value in `en.lproj/Localizable.strings` and retain the key and placeholders. Keep the corresponding `zh-Hans.lproj` entry.
3. Add separate keys when the same Chinese word has different meanings, such as the Downloads tab and the Download button.
4. Run `pip install -r scripts/localization-requirements.txt` and `python3 scripts/validate-localizations.py`. Keep one quoted key and value per line with newline escapes and a trailing semicolon.
5. Build on macOS and run the screen checks in [TEST_REPORT.md](TEST_REPORT.md).

To add a language, add its native display name, identifier and fallback rules to `AppLanguage`, register the project region, and add that locale's tables to all four targets. Extend the validator's locale set and language selection tests, and review any count forms for the language. Update the Live Activity payload and widget locale tests when adding a locale.

## Boundaries and exceptions

The [source exception inventory](scripts/localization-exceptions.json) records Chinese literals retained for integration, content, diagnostics, or behavior shared with upstream. The gate also skips comments, the DEBUG screenshot fixture, and internal `Log` calls. App-supplied labels are localized at the display boundary when their stored values also serve as identifiers. Provider responses and returned content, cloud filenames, paths, and remote web pages can still contain Chinese. Diagnostic exports can include upstream and server diagnostic text.

The Share extension runs in a separate process without an App Group and follows the OS app language. The widget receives the selected language on the next Live Activity update, which can be delayed by iOS. Older activity payloads without the language field use the extension's system localization. Permission prompts, system picker controls, OS-owned controls and third-party web UI follow their respective system or provider settings. A toast or an error string already stored in a download record may retain the language in which it was created. Some upstream synthesized metadata is kept as provided to preserve naming and parser behavior. The current exception list includes such metadata and should be reviewed when expanding presentation coverage.
