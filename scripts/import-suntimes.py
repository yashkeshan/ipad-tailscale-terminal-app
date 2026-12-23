#!/usr/bin/env python3
"""Builds suntimes.json: where each time zone's own city is, for sunrise and sunset.

usage: python3 -I scripts/import-suntimes.py [/usr/share/zoneinfo]

The tables are part of the tz database, which is in the public domain.
"""
import json
import pathlib
import re
import sys

OUTPUT = pathlib.Path(__file__).resolve().parent.parent / \
    "Packages/TotominalKit/Sources/TotominalKit/Resources/suntimes.json"


def degrees(text):
    """Reads ±DDMM, ±DDDMM, ±DDMMSS or ±DDDMMSS."""
    sign, digits = (-1 if text[0] == "-" else 1), text[1:]
    width = 2 if len(digits) in (4, 6) else 3
    value = int(digits[:width]) + int(digits[width:width + 2]) / 60 + int(digits[width + 2:] or 0) / 3600
    return round(sign * value, 2)


def table(path):
    zones = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.startswith("#") or not line.strip():
            continue
        _, position, name = line.split("\t")[:3]
        latitude, longitude = re.fullmatch(r"([+-]\d+)([+-]\d+)", position).groups()
        zones[name] = [degrees(latitude), degrees(longitude)]
    return zones


def links(folder):
    """(target, alias) pairs, from the `backward` source file or the compiled tzdata.zi."""
    backward, compiled = folder / "backward", folder / "tzdata.zi"
    path = backward if backward.exists() else compiled
    for line in path.read_text(encoding="utf-8").splitlines():
        words = line.split("#")[0].split()
        if len(words) == 3 and words[0] in ("L", "Link"):
            yield words[1], words[2]


def main():
    folder = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "/usr/share/zoneinfo")
    zones = table(folder / "zone1970.tab")
    # zone1970 folds cities that have agreed since 1970 into one (Oslo into Berlin), which
    # would move their sunset. zone.tab still lists each of them where it is.
    for name, position in table(folder / "zone.tab").items():
        zones.setdefault(name, position)
    pairs = dict((alias, target) for target, alias in links(folder))
    for alias, target in pairs.items():
        seen = {alias}
        while target not in zones and target in pairs and target not in seen:
            seen.add(target)
            target = pairs[target]
        if alias not in zones and target in zones:
            zones[alias] = zones[target]
    OUTPUT.write_text(json.dumps(zones, separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8")
    print(f"wrote {len(zones)} zones")


if __name__ == "__main__":
    main()
