# Building and installing Cloudn

Cloudn targets iOS and iPadOS 17.0 or later. Use macOS and Xcode 16 or later for the synchronized Xcode project. CI uses a GitHub-hosted macOS 15 runner with its latest stable available Xcode. CloudnKit is the local Swift 5.10 package and has no remote SwiftPM dependencies. CI exercises it with Swift 6.1 on Linux and the selected Xcode toolchain on macOS. Next to Xcode, install Python 3.12 and the two validator dependencies.

```sh
python3 -m pip install -r scripts/localization-requirements.txt
python3 scripts/validate-localizations.py
bash scripts/test-core.sh
bash scripts/build-ipa.sh
```

Open `Cloudn.xcodeproj`, select the shared **Cloudn** scheme, and choose an iOS Simulator or a signed device destination for interactive development. The build script resolves the local package, builds for a generic iOS device with signing disabled, validates the bundle resources, packages `Payload/Cloudn.app`, and writes an IPA, `SHA256SUMS.txt` and a build log under `build/distribution`.

## GitHub Actions

Enable Actions on the fork. **CI** runs on branch pushes, pull requests, and manual dispatch. It validates source resources, runs CloudnKit tests, builds and launches the simulator app, then uploads the unsigned device IPA and checksum. **Release** accepts a pushed version tag or manual dispatch on an existing version tag. It requires that the tag match the built marketing version and that release notes exist for the exact tag. The workflow runs the validator and package tests, uploads artifacts, and creates a release with the IPA, checksum, and generated source. It fails if release creation for that tag is rejected, and never overwrites published assets. Ordinary CI uses read-only GitHub permissions.

The fork's CI embeds its own repository in the IPA so in-app updates go to that fork's Releases. To select the same destination in a local build, set `CLOUDN_RELEASE_REPOSITORY=owner/repository` when invoking the build script. An empty setting preserves the upstream update endpoint.

## Installing on an iPhone

1. Download the IPA and `SHA256SUMS.txt` from the same CI artifact or tagged release. Extract the GitHub Actions artifact ZIP if applicable.
2. Run `shasum -a 256 -c SHA256SUMS.txt` from that folder on macOS. On Linux use `sha256sum -c SHA256SUMS.txt`.
3. For AltStore Classic, use **My Apps → +** and choose the IPA. Set up AltServer and the required pairing first. For SideStore, install and configure SideStore and its pairing, then use its IPA import. ESign can import and sign the IPA with a signing identity and provisioning profiles you control. Support for embedded extensions depends on the tool and profiles.
4. Open Cloudn and acknowledge its first-launch notice. Open **My Cloudn → gear → Appearance → Language** to select the interface language.

The unsigned IPA requires signing before normal iOS installation. The app uses `com.mengangs.Cloudn` with `.Share` and `.Widget` extension identifiers. A signed upgrade needs the app identity, team, and provisioned Keychain access to match as required by iOS. The same bundle identifier alone cannot grant access to an original build's files, UserDefaults or Keychain. Cloudn uses the default Keychain access group and the existing service `com.mengangs.Cloudn.accounts`. There are no custom entitlement files or App Groups in the project. Back up files and use the existing credential backup feature before replacing a separately signed install.

## Distribution source

The tagged release workflow generates `altstore.json` from the built IPA and the actual release destination. The source uses that repository's tagged icon, bundle/version/minimum OS read from the IPA, the actual file size and SHA-256, and the matching release notes. After publication the stable source URL is the fork's GitHub Releases latest-download URL for `altstore.json`. You can also host that same generated source on GitHub Pages. The checked-in root `altstore.json` is the original upstream source.

Source decoder inspection covers AltStore and SideStore's `versions`, `sha256`, and `minOSVersion` fields, and LiveContainer's independent support for the version and download fields. See [TEST_REPORT.md](TEST_REPORT.md) for what was executed. A source being readable by an installer does not prove that the app can run in that installer. LiveContainer in particular needs separate checks for Keychain identity, background URLSession transfers, URL handoff from the Share extension, and widget/Live Activity support. No tool-specific device result is asserted for AltStore, SideStore, ESign, LiveContainer, or other signers.
