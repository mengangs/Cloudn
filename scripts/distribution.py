#!/usr/bin/env python3
"""Verify a Cloudn IPA and produce release metadata from the actual archive."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import plistlib
import re
from zipfile import ZipFile

APP = "Payload/Cloudn.app/"
BUNDLE_ID = "com.mengangs.Cloudn"
EXTENSIONS = {
    "CloudnShare": ("Share", "com.apple.share-services"),
    "CloudnWidget": ("Widget", "com.apple.widgetkit-extension"),
}


def inspect(ipa):
    with ZipFile(ipa) as archive:
        entries = archive.namelist()
        lower_entries = {entry.lower() for entry in entries}
        if len(entries) != len(set(entries)) or archive.testzip():
            raise ValueError("Duplicate entries or failed ZIP integrity check")
        info = plistlib.loads(archive.read(APP + "Info.plist"))
        for prefix, bundle_id, extension_point in [(APP, BUNDLE_ID, None)] + [
            (f"{APP}PlugIns/{extension}.appex/", f"{BUNDLE_ID}.{suffix}", point)
            for extension, (suffix, point) in EXTENSIONS.items()
        ]:
            bundle = plistlib.loads(archive.read(prefix + "Info.plist"))
            if bundle["CFBundleIdentifier"] != bundle_id or bundle["MinimumOSVersion"] != "17.0":
                raise ValueError(f"Unexpected bundle identity or minimum OS at {prefix}")
            if bundle.get("CFBundleSupportedPlatforms") != ["iPhoneOS"]:
                raise ValueError(f"Expected an iPhoneOS build at {prefix}")
            if extension_point and bundle.get("NSExtension", {}).get("NSExtensionPointIdentifier") != extension_point:
                raise ValueError(f"Unexpected extension point at {prefix}")
            with archive.open(prefix + bundle["CFBundleExecutable"]) as executable:
                if executable.read(4) not in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"):
                    raise ValueError(f"Missing Mach-O executable at {prefix}")
            for locale in ("en", "zh-Hans"):
                if (prefix + locale + ".lproj/Localizable.strings").lower() not in lower_entries:
                    raise ValueError(f"Missing {locale} resources at {prefix}")
        for locale in ("en", "zh-Hans"):
            for resource in (
                f"{APP}{locale}.lproj/InfoPlist.strings",
                f"{APP}CloudnKit_CloudnKit.bundle/{locale}.lproj/Localizable.strings",
            ):
                if resource.lower() not in lower_entries:
                    raise ValueError(f"Missing {resource}")
        if any("embedded.mobileprovision" in entry or "_CodeSignature/" in entry for entry in entries):
            raise ValueError("The archive contains signing material")
    return info


def make_source(ipa, repository, tag, notes, out):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", repository):
        raise ValueError("Expected owner/repository")
    info = inspect(ipa)
    version = info["CFBundleShortVersionString"]
    if not re.fullmatch(rf"v{re.escape(version)}-localization\.[1-9][0-9]*", tag):
        raise ValueError("Release tag must match the IPA version")
    if ipa.name != "Cloudn.ipa":
        raise ValueError("IPA filename must match the published release asset")
    description = "Browse and download files, cloud shares, and media on your iPhone or iPad."
    base = f"https://github.com/{repository}"
    icon = f"https://raw.githubusercontent.com/{repository}/{tag}/docs/assets/icon-light.png"
    with ipa.open("rb") as file:
        digest = hashlib.file_digest(file, "sha256").hexdigest()
    source = {
        "name": "Cloudn",
        "identifier": "com.mengangs.cloudn.localization.source",
        "description": description,
        "localizedDescription": description,
        "website": base,
        "websiteURL": base,
        "iconURL": icon,
        "apps": [{
            "name": info.get("CFBundleDisplayName", "Cloudn"),
            "bundleIdentifier": info["CFBundleIdentifier"],
            "developerName": "mengangs and Cloudn contributors",
            "localizedDescription": description,
            "iconURL": icon,
            "tintColor": "B4532F",
            "versions": [{
                "version": version,
                "buildVersion": info["CFBundleVersion"],
                "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "localizedDescription": notes.read_text(encoding="utf-8").strip(),
                "downloadURL": f"{base}/releases/download/{tag}/{ipa.name}",
                "size": ipa.stat().st_size,
                "sha256": digest,
                "minOSVersion": info["MinimumOSVersion"],
            }],
        }],
    }
    if not source["apps"][0]["versions"][0]["localizedDescription"]:
        raise ValueError("Release notes are empty")
    out.write_text(json.dumps(source, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    verify = sub.add_parser("verify")
    verify.add_argument("ipa", type=Path)
    source = sub.add_parser("source")
    source.add_argument("ipa", type=Path)
    source.add_argument("--repository", required=True)
    source.add_argument("--tag", required=True)
    source.add_argument("--notes", type=Path, required=True)
    source.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if args.command == "verify":
        info = inspect(args.ipa)
        print(f"Verified {info['CFBundleIdentifier']} {info['CFBundleShortVersionString']}")
    else:
        make_source(args.ipa, args.repository, args.tag, args.notes, args.output)


if __name__ == "__main__":
    main()
