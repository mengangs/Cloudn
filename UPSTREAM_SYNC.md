# Synchronizing Cloudn

The English and Simplified Chinese branch started from [upstream v1.4.2](https://github.com/mengangs/Cloudn/releases/tag/v1.4.2), commit `f6816f54dc0dedfe81b7233e66c7abe87ab5d51c`. GitHub reported upstream `main` as the default development branch at `289586c48ada3ddd8656c95d589c84ee331da3fb` during baseline inspection. The checkout uses `upstream` for `https://github.com/mengangs/Cloudn.git` and `localization/en-zh-Hans` as the localization development branch. A hosted fork, when configured, belongs under `origin`. Other upstream branches include `parse-speed`, `ui-polish`, and `wip-parsers`, `wip-probe`, and `wip-shots`. Release tags in the baseline clone span v1.0.0 through v1.4.2.

Upstream CI already ran CloudnKit tests on Linux and macOS, compiled a generic simulator app, and zipped an unsigned device build under `Payload/Cloudn.app`. Its release workflow published the IPA, checksum and AltStore source, then committed the source back to upstream `main`. This fork reuses Xcode's build scheme and IPA layout. Release publishing uses an existing tag and puts its source in the release artifacts.

If you cloned the portable Git bundle, add upstream with `git remote add upstream https://github.com/mengangs/Cloudn.git`.

1. Fetch release tags and confirm the new stable version on upstream GitHub Releases. If the fork and upstream use the same version tag names, fetch upstream tags into a local namespaced ref.
   ```sh
   git fetch upstream main 'refs/tags/*:refs/tags/upstream/*'
   git switch localization/en-zh-Hans
   git switch -c sync/upstream-release
   git merge --no-commit --no-ff refs/tags/upstream/NEW_STABLE_TAG
   ```
2. Keep upstream fixes, dependencies and license notices. Reconcile conflicts with the smallest localization changes. Preserve resource keys, container identifiers and storage formats used by existing installs. Compare changes in release, signing, app and extension configuration.
3. Run the localization validator. Translate new user-facing strings and only add exception records for intentional integration or content values. Check new screens and any target added upstream.
4. Run the core suite, build the simulator and IPA, and run the device checklist in [TEST_REPORT.md](TEST_REPORT.md). Update this baseline and the changelog. Submit the branch to the fork for review.
5. After merging, choose a unique fork marketing version and a release tag such as `v1.4.3-localization.1`, update matching notes and build number, and publish by pushing that tag to the fork. Keep release tags off synchronization branches.

Review new upstream Releases before staging a merge. The upstream live and screenshot workflows remain separate from release publishing. The validator catches new Chinese literals during each synchronization PR.

On a fork with GitHub Actions enabled, the optional **Propose an upstream sync** workflow checks GitHub's latest stable release on demand. Enable repository Actions permission to create pull requests before using it. It proposes a PR only when Git can merge the upstream tag and localization validation passes. If the merge or validator fails, use the manual procedure to resolve the conflicts or new strings. Trigger CI on the proposed branch manually if GitHub suppresses workflows on PRs created with its built-in token.
