#!/usr/bin/env python3
"""Checks that the hand-written Xcode project parses and every object ID resolves."""
import pathlib
import re
import sys
import xml.etree.ElementTree as ET

root = pathlib.Path(__file__).resolve().parent.parent


def parse(text):
    token = re.compile(r'\s+|//[^\n]*|/\*.*?\*/|("(?:\\.|[^"\\])*")|([{}()=;,])|([^\s{}()=;,"/]+(?:/[^\s{}()=;,"*]+)*)', re.S)
    tokens, pos = [], 0
    while pos < len(text):
        m = token.match(text, pos)
        if not m:
            raise SystemExit(f"cannot read project near: {text[pos:pos + 60]!r}")
        pos = m.end()
        if m.group(1) is not None:
            tokens.append(("s", m.group(1)[1:-1]))
        elif m.group(2):
            tokens.append(("p", m.group(2)))
        elif m.group(3):
            tokens.append(("s", m.group(3)))
    index = 0

    def expect(char):
        nonlocal index
        if tokens[index] != ("p", char):
            raise SystemExit(f"expected {char!r}, found {tokens[index][1]!r}")
        index += 1

    def value():
        nonlocal index
        kind, item = tokens[index]
        index += 1
        if (kind, item) == ("p", "{"):
            result = {}
            while tokens[index] != ("p", "}"):
                key = value()
                expect("=")
                if key in result:
                    raise SystemExit(f"duplicate key {key}")
                result[key] = value()
                expect(";")
            index += 1
            return result
        if (kind, item) == ("p", "("):
            result = []
            while tokens[index] != ("p", ")"):
                result.append(value())
                if tokens[index] == ("p", ","):
                    index += 1
            index += 1
            return result
        if kind != "s":
            raise SystemExit(f"unexpected {item!r}")
        return item

    return value()


project = parse((root / "Totominal.xcodeproj/project.pbxproj").read_text())
objects = project["objects"]
identifier = re.compile(r"^CA[0-9A-F]{22}$")


def check(item, where):
    if isinstance(item, dict):
        for key, child in item.items():
            if identifier.match(key) and key not in objects:
                raise SystemExit(f"{where}: unknown object {key}")
            check(child, f"{where}.{key}")
    elif isinstance(item, list):
        for child in item:
            check(child, where)
    elif identifier.match(item) and item not in objects:
        raise SystemExit(f"{where}: unknown object {item}")


check(project, "project")
for name, obj in objects.items():
    if "isa" not in obj:
        raise SystemExit(f"{name} has no isa")
    if obj["isa"] == "PBXFileSystemSynchronizedRootGroup" and not (root / obj["path"]).is_dir():
        raise SystemExit(f"missing folder {obj['path']}")
    if obj["isa"] == "XCBuildConfiguration" and obj["buildSettings"].get("DEVELOPMENT_TEAM"):
        raise SystemExit("a development team is committed")

scheme = ET.parse(root / "Totominal.xcodeproj/xcshareddata/xcschemes/Totominal.xcscheme")
for reference in scheme.iter("BuildableReference"):
    if reference.get("BlueprintIdentifier") not in objects:
        raise SystemExit(f"scheme refers to unknown target {reference.get('BlueprintName')}")
# Without this line SwiftUI can draw the value from before a change (docs/ARCHITECTURE.md).
notice = "private let _$observationRegistrar = LateNotice()"
for folder in ("App", "Packages/TotominalKit/Sources"):
    for path in sorted((root / folder).rglob("*.swift")):
        if path.name == "LateNotice.swift":
            continue
        text = path.read_text()
        if len(re.findall(r"^\s*@Observable\b", text, re.M)) != text.count(notice):
            raise SystemExit(f"{path.relative_to(root)}: every @Observable class needs `{notice}`")
print(f"project ok: {len(objects)} objects")
