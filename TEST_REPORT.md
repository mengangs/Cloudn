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

## Requires macOS or iPhone

The macOS workflows specify simulator compilation and launch in English, Simplified Chinese and French (unsupported locale), an unsigned device build, compiled bundle localization checks, and IPA structure/checksum verification. The simulator smoke script checks launch and termination, while the screens and picker require interaction. Local Linux has no Xcode or iOS SDK. The Linux verification produced no device IPA. GitHub Actions provides the device build and publication status.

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

Review the language and data constraints in [LOCALIZATION.md](LOCALIZATION.md) and [BUILD.md](BUILD.md). Linux checks cannot verify signers, entitlements on an installed build, or iOS app lifetime behavior.
