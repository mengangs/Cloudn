#!/usr/bin/env python3
"""Validate Cloudn's native string tables, their Swift call sites, and bundle membership."""
import argparse
from collections import Counter
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys

from tree_sitter import Language, Parser
import tree_sitter_swift

ROOT = Path(__file__).resolve().parent.parent
LOCALES = ("en", "zh-Hans")
TARGETS = {
    "Cloudn": ("Cloudn", ""),
    "CloudnKit/Sources/CloudnKit": ("CloudnKit/Sources/CloudnKit/Resources", "CloudnKit_CloudnKit.bundle"),
    "CloudnShare": ("CloudnShare", "PlugIns/CloudnShare.appex"),
    "CloudnWidget": ("CloudnWidget", "PlugIns/CloudnWidget.appex"),
}
TABLE_CALLS = {"l10n", "state.l10n", "coreText", "coreMessage"}
LITERALS = {"line_string_literal", "multi_line_string_literal", "raw_string_literal"}
ENTRY = re.compile(r'\s*("(?:[^"\\]|\\.)*")\s*=\s*("(?:[^"\\]|\\.)*")\s*;\s*')
HAN = re.compile(r"[\u3400-\u9fff]")
SPECIFIER = re.compile(r"%(?:(\d+)\$)?(@|lld|ld|d|u|s|f|\.[0-9]+f)")
SWIFT = Parser(Language(tree_sitter_swift.language()))


def table(path, errors):
    entries = {}
    if not path.is_file():
        errors.append(f"{path}: missing table")
        return entries
    for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("//"):
            continue
        match = ENTRY.fullmatch(line)
        if not match:
            errors.append(f"{path}:{number}: invalid .strings entry")
            continue
        try:
            key, value = map(json.loads, match.groups())
        except ValueError as error:
            errors.append(f"{path}:{number}: {error}")
            continue
        if key in entries:
            errors.append(f"{path}:{number}: duplicate key {key!r}")
        if not key.strip() or not value.strip():
            errors.append(f"{path}:{number}: blank key or translation")
        entries[key] = value
    return entries


def format_tokens(value):
    tokens = Counter()
    bad = False
    i = 0
    implicit = 0
    while (i := value.find("%", i)) >= 0:
        if value.startswith("%%", i):
            i += 2
            continue
        match = SPECIFIER.match(value, i)
        if match:
            position, kind = match.groups()
            implicit += position is None
            tokens[(int(position) if position else implicit, kind)] += 1
            i = match.end()
        else:
            bad = True
            i += 1
    return tokens, bad


def compare_tables(directory, name, errors):
    catalogs = {lang: table(ROOT / directory / f"{lang}.lproj" / name, errors) for lang in LOCALES}
    for lang in LOCALES:
        other = "en" if lang == "zh-Hans" else "zh-Hans"
        for key in sorted(catalogs[other].keys() - catalogs[lang].keys()):
            errors.append(f"{directory}/{lang}.lproj/{name}: missing {key!r}")
    for key in catalogs["en"].keys() & catalogs["zh-Hans"].keys():
        source = catalogs["zh-Hans"][key]
        expected, bad_source = format_tokens(source)
        for lang, entries in catalogs.items():
            value = entries[key]
            actual, bad = format_tokens(value)
            if actual != expected or (expected and (bad or bad_source)):
                errors.append(f"{directory}/{lang}.lproj/{name}: format mismatch for {key!r}")
            if lang == "en" and HAN.search(value) and key not in {"简体中文", "license.attribution"}:
                errors.append(f"{directory}/en.lproj/{name}: Chinese text in English translation for {key!r}")
    return catalogs["en"]


def nodes(node):
    yield node
    for child in node.named_children:
        yield from nodes(child)


def call_name(node):
    if node.type == "call_expression":
        return node.named_children[0].text.decode()
    return ""


def ancestors(node):
    while node.parent is not None:
        node = node.parent
        yield node


def is_key(node):
    argument = node.parent
    if argument is None or argument.type != "value_argument":
        return False
    arguments = argument.parent
    if arguments.type != "value_arguments" or arguments.named_children[0] != argument:
        return False
    call = arguments.parent.parent
    callee = call_name(call)
    return callee in TABLE_CALLS or any(callee.endswith(f" + {name}") for name in TABLE_CALLS)


def contents(node):
    if node.type == "line_string_literal":
        return "".join(child.text.decode() for child in node.named_children if child.type != "interpolated_expression")
    return node.text.decode()


def source_check(directory, keys, exceptions, errors):
    used = set()
    observed = set()
    for path in sorted((ROOT / directory).rglob("*.swift")):
        relative = path.relative_to(ROOT).as_posix()
        if relative == "Cloudn/App/ScreenshotMode.swift":
            continue
        for node in nodes(SWIFT.parse(path.read_bytes()).root_node):
            if node.type not in LITERALS:
                continue
            if is_key(node):
                try:
                    key = json.loads(node.text.decode())
                except ValueError:
                    errors.append(f"{relative}:{node.start_point[0] + 1}: use a literal .strings key")
                    continue
                used.add(key)
                arguments = len(node.parent.parent.named_children) - 1
                tokens, bad = format_tokens(key)
                if key not in keys:
                    errors.append(f"{relative}:{node.start_point[0] + 1}: unknown localization key {key!r}")
                if arguments and (bad or {i for i, _ in tokens} != set(range(1, arguments + 1)) or
                                  any(kind != "@" for _, kind in tokens)):
                    errors.append(f"{relative}:{node.start_point[0] + 1}: interpolation does not match {key!r}")
                if not arguments and tokens:
                    errors.append(f"{relative}:{node.start_point[0] + 1}: missing arguments for {key!r}")
                continue
            text = contents(node)
            if not HAN.search(text) or any(call_name(parent).startswith("Log.") for parent in ancestors(node)):
                continue
            signature = (relative, text)
            if signature not in exceptions:
                errors.append(f"{relative}:{node.start_point[0] + 1}: untranslated Chinese literal {text[:140]!r}")
            observed.add(signature)
    return used, observed


def check_project(errors):
    project = (ROOT / "Cloudn.xcodeproj/project.pbxproj").read_text()
    for target in ("Cloudn", "CloudnShare", "CloudnWidget"):
        group = re.search(
            r"(\w{24}) /\* " + target + r" \*/ = \{\s*isa = PBXFileSystemSynchronizedRootGroup;\s*path = "
            + target + r";",
            project,
        )
        membership = group and re.search(
            r"fileSystemSynchronizedGroups = \(\s*" + group[1] + r" /\* " + target + r" \*/,\s*\);\s*name = " + target + r";",
            project,
        )
        if not membership:
            errors.append(f"{target}: localization directory is outside its synchronized target group")
    regions = re.search(r"knownRegions = \((.*?)\);", project, re.S)
    if not regions or not all(lang in regions[1] for lang in LOCALES):
        errors.append("The Xcode project must register both locales")
    if not re.search(r'defaultLocalization:\s*"(en|zh-Hans)"', (ROOT / "CloudnKit/Package.swift").read_text()):
        errors.append("CloudnKit lacks a SwiftPM defaultLocalization")
    info = plistlib.loads((ROOT / "Config/Info.plist").read_bytes())
    if "CFBundleURLTypes" not in info or "INFOPLIST_KEY_NSPhotoLibraryAddUsageDescription" not in project:
        errors.append("App Info.plist wiring changed. Check localization and extension handoff.")


def check_built(app, errors):
    for source, (resources, path) in TARGETS.items():
        bundle = app / path
        tables = ["Localizable.strings"] + (["InfoPlist.strings"] if source == "Cloudn" else [])
        for lang in LOCALES:
            directories = [p for p in bundle.glob("*.lproj") if p.stem.lower() == lang.lower()]
            for name in tables:
                if len(directories) != 1 or not (directories[0] / name).is_file():
                    errors.append(f"{bundle}: missing built resource {lang}.lproj/{name}")
                    continue
                built = directories[0] / name
                try:
                    try:
                        contents = plistlib.loads(built.read_bytes())
                    except plistlib.InvalidFileException:
                        contents = plistlib.loads(subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", str(built)]))
                except (OSError, ValueError, plistlib.InvalidFileException, subprocess.CalledProcessError):
                    errors.append(f"{built}: compiled table cannot be read")
                    continue
                expected = table(ROOT / resources / f"{lang}.lproj" / name, errors)
                if contents != expected:
                    errors.append(f"{built}: compiled table differs from its source")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--built-app", type=Path, help="Also check resources copied into a built Cloudn.app")
    options = parser.parse_args()
    errors = []
    seen = set()
    records = json.loads((ROOT / "scripts/localization-exceptions.json").read_text())
    exceptions = {(record["file"], record["literal"]): record["reason"] for record in records}
    if len(exceptions) != len(records) or any(not reason for reason in exceptions.values()):
        errors.append("Exception records must be unique and include their reasons")
    check_project(errors)
    compare_tables("Cloudn", "InfoPlist.strings", errors)
    for directory, (resource, _) in TARGETS.items():
        keys = compare_tables(resource, "Localizable.strings", errors)
        used, observed = source_check(directory, keys, exceptions, errors)
        seen.update(observed)
        print(f"{directory}: {len(keys)} bilingual entries, {len(used)} literal references")
    for path, literal in sorted(exceptions.keys() - seen):
        errors.append(f"{path}: remove stale exception {literal[:100]!r}")
    if options.built_app:
        check_built(options.built_app, errors)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"Localization verified. {len(seen)} intentional source exceptions.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
