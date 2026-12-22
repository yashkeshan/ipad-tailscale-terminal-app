#!/usr/bin/env python3
"""Builds themes.json from mbadolato/iTerm2-Color-Schemes (MIT).

usage: python3 -I scripts/import-themes.py /path/to/iTerm2-Color-Schemes

Colour values are copied exactly from the `ghostty/` directory. The two Totominal themes
are original and defined below.
"""
import json
import pathlib
import subprocess
import sys

OUTPUT = pathlib.Path(__file__).resolve().parent.parent / \
    "Packages/TotominalKit/Sources/TotominalKit/Resources/themes.json"

# id, display name, file name in ghostty/
THEMES = [
    ("catppuccin-mocha", "Catppuccin Mocha", "Catppuccin Mocha"),
    ("catppuccin-macchiato", "Catppuccin Macchiato", "Catppuccin Macchiato"),
    ("catppuccin-frappe", "Catppuccin Frappé", "Catppuccin Frappe"),
    ("catppuccin-latte", "Catppuccin Latte", "Catppuccin Latte"),
    ("dracula", "Dracula", "Dracula"),
    ("nord", "Nord", "Nord"),
    ("gruvbox-dark", "Gruvbox Dark", "Gruvbox Dark"),
    ("gruvbox-light", "Gruvbox Light", "Gruvbox Light"),
    ("tokyonight", "Tokyo Night", "TokyoNight"),
    ("tokyonight-storm", "Tokyo Night Storm", "TokyoNight Storm"),
    ("tokyonight-day", "Tokyo Night Day", "TokyoNight Day"),
    ("rose-pine", "Rosé Pine", "Rose Pine"),
    ("rose-pine-moon", "Rosé Pine Moon", "Rose Pine Moon"),
    ("rose-pine-dawn", "Rosé Pine Dawn", "Rose Pine Dawn"),
    ("solarized-dark", "Solarized Dark", "iTerm2 Solarized Dark"),
    ("solarized-light", "Solarized Light", "iTerm2 Solarized Light"),
    ("atom-one-dark", "Atom One Dark", "Atom One Dark"),
    ("atom-one-light", "Atom One Light", "Atom One Light"),
    ("kanagawa-wave", "Kanagawa Wave", "Kanagawa Wave"),
    ("everforest-dark", "Everforest Dark", "Everforest Dark Med"),
    ("everforest-light", "Everforest Light", "Everforest Light Med"),
    ("github-dark", "GitHub Dark", "GitHub Dark Default"),
    ("github-light", "GitHub Light", "GitHub Light Default"),
    ("night-owl", "Night Owl", "Night Owl"),
    ("ayu-mirage", "Ayu Mirage", "Ayu Mirage"),
    ("monokai-classic", "Monokai Classic", "Monokai Classic"),
]

OWN = [
    {
        "id": "midnight-zone", "name": "Midnight Zone",
        "background": "#06141b", "foreground": "#d5e6ea", "cursor": "#ffb454",
        "cursorText": "#06141b", "selectionBackground": "#1d4552", "selectionForeground": "#f2fbfc",
        "ansi": ["#0d242d", "#ff6b6b", "#5fd39a", "#ffb454", "#5aa9ff", "#c792ea", "#3fd0d4", "#b9cdd2",
                 "#4f6d77", "#ff8f8f", "#86e8b4", "#ffd08a", "#8cc4ff", "#dcb2f5", "#7ee8ea", "#eef8fa"],
    },
    {
        "id": "sunlit-zone", "name": "Sunlit Zone",
        "background": "#f6fbfb", "foreground": "#0f2e38", "cursor": "#b35c00",
        "cursorText": "#ffffff", "selectionBackground": "#c3e4e8", "selectionForeground": "#0f2e38",
        "ansi": ["#0f2e38", "#b3261e", "#1b7a45", "#8a5a00", "#1d5fb8", "#7b3fa8", "#0b6e75", "#5c747b",
                 "#3c5861", "#d03a2f", "#238c52", "#a46a00", "#2a72d4", "#9150c2", "#11828a", "#0b222a"],
    },
]


def parse(path):
    values = {"ansi": [None] * 16}
    keys = {"background": "background", "foreground": "foreground", "cursor-color": "cursor",
            "cursor-text": "cursorText", "selection-background": "selectionBackground",
            "selection-foreground": "selectionForeground"}
    for line in path.read_text(encoding="utf-8").splitlines():
        if "=" not in line:
            continue
        key, value = (part.strip() for part in line.split("=", 1))
        if key == "palette":
            index, colour = (part.strip() for part in value.split("=", 1))
            if int(index) < 16:
                values["ansi"][int(index)] = colour.lower()
        elif key in keys:
            values[keys[key]] = value.lower()
    missing = [k for k in keys.values() if k not in values]
    if missing or None in values["ansi"]:
        raise SystemExit(f"{path.name}: missing {missing or 'palette entries'}")
    return values


def is_dark(colour):
    r, g, b = (int(colour[i:i + 2], 16) for i in (1, 3, 5))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b < 128


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    source = pathlib.Path(sys.argv[1])
    revision = subprocess.run(["git", "-C", str(source), "rev-parse", "HEAD"],
                              capture_output=True, text=True, check=False).stdout.strip()
    themes = list(OWN)
    for ident, name, file in THEMES:
        themes.append({"id": ident, "name": name, **parse(source / "ghostty" / file)})
    for theme in themes:
        theme["isDark"] = is_dark(theme["background"])
    document = {
        "source": "https://github.com/mbadolato/iTerm2-Color-Schemes",
        "revision": revision,
        "themes": themes,
    }
    OUTPUT.write_text(json.dumps(document, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"wrote {len(themes)} themes")


if __name__ == "__main__":
    main()
