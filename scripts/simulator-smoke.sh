#!/usr/bin/env bash
set -euo pipefail
app="${1:?Pass the path to a simulator Cloudn.app}"
simulator="$(xcrun simctl list devices booted -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next((d["udid"] for group in devices.values() for d in group if d["state"] == "Booted"), ""))
')"
created=false
if [[ -z "$simulator" ]]; then
    IFS=$'\t' read -r type runtime < <(xcrun simctl list -j | python3 -c '
import json, sys
config = json.load(sys.stdin)
runtimes = [r for r in config["runtimes"] if r["isAvailable"] and r["identifier"].split(".")[-1].startswith("iOS-")]
runtime = max(runtimes, key=lambda r: tuple(map(int, r["version"].split("."))))
phones = [d for d in runtime["supportedDeviceTypes"] if d["name"].startswith("iPhone")]
print(phones[-1]["identifier"], runtime["identifier"], sep="\t")
')
    simulator="$(xcrun simctl create "Cloudn CI Smoke" "$type" "$runtime")"
    created=true
    xcrun simctl boot "$simulator"
fi
cleanup() {
    if "$created"; then
        xcrun simctl shutdown "$simulator" || true
        xcrun simctl delete "$simulator" || true
    fi
}
trap cleanup EXIT
xcrun simctl bootstatus "$simulator" -b
xcrun simctl install "$simulator" "$app"
bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist")
for language in en zh-Hans fr; do
    xcrun simctl launch "$simulator" "$bundle" -AppleLanguages "($language)"
    sleep 3
    xcrun simctl terminate "$simulator" "$bundle"
done
