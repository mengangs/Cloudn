# Cloudn localization test report

The baseline is Cloudn v1.4.2 at `f6816f54dc0dedfe81b7233e66c7abe87ab5d51c`. This branch sets build 16 and marketing version 1.4.3. The development host is Linux x86-64.

## Executed checks

- A clean Swift 6.1 Linux build compiled CloudnKit and ran its suite with the local HTTP fixture server. XCTest reported 702 tests, with 677 passed, 25 skipped and zero failures. All 25 skips were opt-in live provider checks requiring `CLOUDN_LIVE=1`. The separate macOS Live parse workflow controls those external-service checks.
- All four localization tests passed. They cover language resolution and unsupported preferences, loading a saved preference in a new manager, the bundled English and Simplified Chinese templates and interpolation, and retention of original diagnostics. Preference tests recreate the manager in the test process. They do not exercise an iOS relaunch.
- Python localization validation checked bilingual coverage, placeholder parity and call-site argument counts, exception inventory, and Xcode group wiring. Negative probes correctly rejected missing translations in either language, empty values, duplicate keys, invalid syntax, wrong types, lost placeholders, hardcoded Chinese, and missing target membership.
- Swift 6.1 parsed the app, Share extension, and widget sources on Linux. This checks syntax. The Apple framework APIs and Xcode target build phases require Xcode.
- Checked Git whitespace, workflow YAML with actionlint, and shell/Python syntax.
- Exercised IPA verification and source metadata generation with a synthetic ZIP test fixture. The script rejected a mismatched release tag and missing widget bundle. A separate synthetic bundle exercised binary string table verification and was rejected after changing its compiled English resource. The fixtures contain no runnable app and were discarded.
- Invoked the unsigned IPA build script. It stopped at the Xcode availability check.

## macOS verification

- On GitHub-hosted Intel macOS with Xcode 26.3, the [core and simulator job](https://github.com/wacns/Cloudn/actions/runs/51859484287/job/160330928658) ran 703 core tests with 678 passed, 25 opt-in live tests skipped and no failures. It compiled the simulator target, verified the compiled bilingual tables, and launched the app with English, Simplified Chinese and French OS language preferences.
- The [earlier device build](https://github.com/wacns/Cloudn/actions/runs/51859010548/job/160329438987) compiled successfully. Its package check stopped at the argument order of Apple’s `lipo` command. The initial macOS test fixture timeout was corrected by launching Swift tests and the bound loopback server from one supervisor process.
- The 25 original skips were opt-in live provider probes. A separate macOS run in the same job executed and passed all three selected public Google Drive fixture checks (file, folder, and slides). The other 22 opt-in provider probes were outside that check.

## Published IPA

- [Release v1.4.3-localization.3](https://github.com/wacns/Cloudn/releases/tag/v1.4.3-localization.3) packages version 1.4.3, build 16, from the tagged source. The [macOS build](https://github.com/wacns/Cloudn/actions/runs/51861404199/job/160337085074) produced the unsigned IPA. The [publication workflow](https://github.com/wacns/Cloudn/actions/runs/51862677311) checked the tag, verified the app source matched the successful macOS test and simulator build steps, and published all three assets.
- Downloaded the IPA, SHA-256 file and source JSON from their unauthenticated public URLs. Independently checked ZIP integrity, both language resource bundles, Info.plist metadata, the arm64 device executables, the Share and WidgetKit extension identifiers, and the absence of embedded provisioning profiles or entitlement slots. The archive contains no embedded frameworks or dylibs. The source's icon URL resolves and its size and SHA-256 match the archive. The packaged update repository is `wacns/Cloudn`.
- Bundle ID `com.mengangs.Cloudn`, minimum iOS 17.0, size 9,343,964 bytes. SHA-256 `603164badd71603fb5f8b090210bb3bad0a6f0e2b569067c8b803af21e42e434`.

## Device verification checklist

For the simulator and physical iPhone run, use a fresh install for onboarding and test an upgrade only with compatible signing. Check the following.

| Area | Verification |
| --- | --- |
| Launch and fallback | Launch with an English, Simplified Chinese, and unsupported OS language. Verify onboarding, tab labels and the default selection. |
| Runtime picker | Switch English → 简体中文 → System Default while Settings is open. Navigate back, switch tabs, and revisit alerts, menus and sheets. |
| Relaunch | Quit and relaunch after each selection. Verify language, other preferences, existing downloads and configured accounts. |
| Layout | Inspect all affected flow screens in light/dark mode, the smallest supported iPhone, iPad, and accessibility Dynamic Type. Check long English labels, titles, progress, alerts, menus, and VoiceOver output. |
| Provider and storage regression | Resolve a permitted sample URL, browse a provider, authenticate, trigger a real download/upload, open a file and test notification text. Check password retries and expired-link refresh. |
| System surfaces | Exercise Photos permission, Files picker, Share extension, Home Screen quick actions, Live Activity and Dynamic Island. Exercise background transfer, foreground resume and delivery of a share to the app. |
| Signing and upgrades | Verify installation on each desired signing tool with suitable profiles, and verify sandbox/Keychain persistence using a matching signing team and App ID. |
| Distribution | Validate the produced ZIP payload and SHA-256, download the published asset, import the source in each client, and install; inspect extensions after the tool re-signs the IPA. |

The project has upstream screenshot automation for its debug fixtures. The layout and complete end-to-end screen sweeps described here have no results from this Linux workspace.

## Source format review

| Client | Static review | Device result |
| --- | --- | --- |
| AltStore | Its AppVersion decoder supports version, date, download URL, file size, SHA-256 and minimum OS. [AppVersion.swift](https://github.com/altstoreio/AltStore/blob/develop/AltStoreCore/Model/AppVersion.swift) | Pending |
| SideStore | Its independent AppVersion decoder supports the same fields. [AppVersion.swift](https://github.com/SideStore/SideStore/blob/develop/AltStore/Core/Model/AppVersion.swift) | Pending |
| LiveContainer | Its source importer reads the app and versions arrays, version, date, download URL and size. Its version model does not expose checksum verification. [LCAltStoreSourcesView.swift](https://github.com/LiveContainer/LiveContainer/blob/main/LiveContainerSwiftUI/Views/LCAltStoreSourcesView.swift) | Guest extensions are unsupported by the host. Cloudn launch, background transfers, Files and Keychain behavior require device testing. |
| ESign | The artifact format is an unsigned IPA for compatible signing. | Pending |

Review the language and data constraints in [LOCALIZATION.md](LOCALIZATION.md) and [BUILD.md](BUILD.md). The simulator and unsigned device archive cannot verify signers, entitlements on an installed build, or iOS app lifetime behavior.
