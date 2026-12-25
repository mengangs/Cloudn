#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

name="${1:-Cloudn-unsigned}"
case "$name" in
  *[!a-zA-Z0-9._-]*|.*|'') echo "Invalid artifact name: $name" >&2; exit 2 ;;
esac
command -v xcodebuild >/dev/null || { echo "Xcode is required to build the iOS IPA." >&2; exit 1; }

output="$PWD/build/distribution"
stage="$(mktemp -d "$PWD/build-package.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$output" "$stage/Payload"
settings=(CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="")
if [[ -n "${CLOUDN_RELEASE_REPOSITORY:-}" ]]; then
  settings+=("CLOUDN_RELEASE_REPOSITORY=$CLOUDN_RELEASE_REPOSITORY")
fi

xcodebuild -project Cloudn.xcodeproj -scheme Cloudn -resolvePackageDependencies
xcodebuild -project Cloudn.xcodeproj -scheme Cloudn -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/build/device" \
  "${settings[@]}" build | tee "$output/device-build.log"

app="$PWD/build/device/Build/Products/Release-iphoneos/Cloudn.app"
python3 scripts/validate-localizations.py --built-app "$app"
ditto "$app" "$stage/Payload/Cloudn.app"
(cd "$stage" && zip -qry "$name.ipa" Payload)
python3 scripts/distribution.py verify "$stage/$name.ipa"
mv "$stage/$name.ipa" "$output/"
(cd "$output" && shasum -a 256 "$name.ipa" > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
