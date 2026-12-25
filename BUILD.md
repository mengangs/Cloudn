# Building and installing Cloudn

The verified public IPA, checksum, and source are available in the [localization release](https://github.com/wacns/Cloudn/releases/tag/v1.4.3-localization.3).

Cloudn targets iOS and iPadOS 17.0 or later. Use macOS and Xcode 16 or later for the synchronized Xcode project. CI uses a GitHub-hosted Intel macOS 15 runner with its latest stable available Xcode. CloudnKit is the local Swift 5.10 package and has no remote SwiftPM dependencies. CI exercises it with Swift 6.1 on Linux and the selected Xcode toolchain on macOS. Next to Xcode, install Python 3.12 and the two validator dependencies.

```sh
python3 -m pip install -r scripts/localization-requirements.txt
python3 scripts/validate-localizations.py
bash scripts/test-core.sh
bash scripts/build-ipa.sh
```

Open `Cloudn.xcodeproj`, select the shared **Cloudn** scheme, and choose an iOS Simulator or a signed device destination for interactive development. The build script resolves the local package, builds for a generic iOS device with signing disabled, validates the bundle resources, packages `Payload/Cloudn.app`, and writes an IPA, `SHA256SUMS.txt` and a build log under `build/distribution`.

## GitHub Actions

Enable Actions on the fork. **CI** runs on branch pushes, pull requests, and manual dispatch. It validates source resources, uploads the built unsigned device IPA and checksum, builds and launches the simulator app, and runs CloudnKit tests. **Release** accepts a pushed version tag or manual dispatch on an existing version tag. It requires a tag such as `v1.4.3-localization.1` whose numeric version matches the built marketing version and that release notes exist for the exact tag. The workflow runs the validator and package tests, uploads artifacts, and creates a release with `Cloudn.ipa`, `Cloudn.ipa.sha256`, and `source.json`. It fails if release creation for that tag is rejected, and never overwrites published assets. Ordinary CI uses read-only GitHub permissions.

The fork's CI embeds its own repository in the IPA so in-app updates go to that fork's Releases. To select the same destination in a local build, set `CLOUDN_RELEASE_REPOSITORY=owner/repository` when invoking the build script. An empty setting preserves the upstream update endpoint.

## Installing on an iPhone

1. Download the IPA and checksum from the same CI artifact or tagged release. Extract the GitHub Actions artifact ZIP if applicable.
2. Run `shasum -a 256 -c Cloudn.ipa.sha256` from that folder on macOS. On Linux use `sha256sum -c Cloudn.ipa.sha256`. CI artifacts use `SHA256SUMS.txt` as the checksum filename.
3. For AltStore Classic, use **My Apps → +** and choose the IPA. Set up AltServer and the required pairing first. For SideStore, install and configure SideStore and its pairing, then use its IPA import. ESign can import and sign the IPA with a signing identity and provisioning profiles you control. Support for embedded extensions depends on the tool and profiles.
4. Open Cloudn and acknowledge its first-launch notice. Open **My Cloudn → gear → Appearance → Language** to select the interface language.

The unsigned IPA requires signing before normal iOS installation. The app uses `com.mengangs.Cloudn` with `.Share` and `.Widget` extension identifiers. A signed upgrade needs the app identity, team, and provisioned Keychain access to match as required by iOS. The same bundle identifier alone cannot grant access to an original build's files, UserDefaults or Keychain. Cloudn uses the default Keychain access group and the existing service `com.mengangs.Cloudn.accounts`. There are no custom entitlement files or App Groups in the project. Back up files and use the existing credential backup feature before replacing a separately signed install.

## Distribution source

The tagged release workflow generates `source.json` from the built IPA and the actual release destination. The source uses that repository's tagged icon, bundle/version/minimum OS read from the IPA, the actual file size and SHA-256, and the matching release notes. After publication the stable source URL is the fork's GitHub Releases latest-download URL for `source.json`. You can also host that same generated source on GitHub Pages. The checked-in root `altstore.json` is the original upstream source.

Source decoder inspection covers AltStore and SideStore's `versions`, `sha256`, and `minOSVersion` fields, and LiveContainer's independent support for the version and download fields. See [TEST_REPORT.md](TEST_REPORT.md) for what was executed. A source being readable by an installer does not prove that the app can run in that installer. LiveContainer in particular needs separate checks for Keychain identity, background URLSession transfers, URL handoff from the Share extension, and widget/Live Activity support. No tool-specific device result is asserted for AltStore, SideStore, ESign, LiveContainer, or other signers.

## Install in LiveContainer

1. Install the official LiveContainer on your iPhone using its supported SideStore or AltStore setup.
2. Download the release's `Cloudn.ipa` to Files and check it against `Cloudn.ipa.sha256`.
3. Open LiveContainer, tap **+**, and select the IPA. Launch Cloudn from LiveContainer. Use a new container if you want Cloudn isolated from a previous Cloudn guest's data.
4. Open **My Cloudn → gear → Appearance → Language** in Cloudn.

LiveContainer's documented guest-app limitations prevent registration of Cloudn's Share extension and WidgetKit extension, so the share-sheet entry and download Live Activity are unavailable in that environment. Guest apps run under the host's sandbox with reassigned Keychain groups. Test background transfers, external file access, sign-in persistence, and direct launch on your device before relying on them. Standalone signed installation can retain extensions when the signer and provisioning profiles support them. [LiveContainer installation and limitations](https://github.com/LiveContainer/LiveContainer#limitations)
