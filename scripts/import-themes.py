#!/usr/bin/env python3
"""Builds themes.json from mbadolato/iTerm2-Color-Schemes (MIT).

usage: python3 -I scripts/import-themes.py /path/to/iTerm2-Color-Schemes

Colour values are copied exactly from the `ghostty/` directory. The Totominal themes
are original: see `own()`.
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

# Our comfort palettes are made by docs/design/comfort-palettes.py and read from its output,
# in the order they are offered.
PALETTES = pathlib.Path(__file__).resolve().parent.parent / "docs/design/palettes.json"
COMFORT = ["dawn", "linen", "dusk", "moss", "ember"]

# The first Totominal Dusk, kept under its own name.
VIOLET = {
    "id": "totominal-violet", "name": "Totominal Violet",
    "background": "#140c2b", "foreground": "#e9e3ff", "cursor": "#ffc43d",
    "cursorText": "#140c2b", "selectionBackground": "#4a1f6e", "selectionForeground": "#fbf9ff",
    "ansi": ["#2a1d4d", "#ff7a5c", "#7fd9a0", "#ffc43d", "#8fa8ff", "#d98ae8", "#72d5dd", "#c9bcff",
             "#6f5f9c", "#ff9a83", "#a0e8ba", "#ffd577", "#b0c1ff", "#e9aaf4", "#99e6ec", "#f6f3ff"],
}


def own():
    palettes = json.loads(PALETTES.read_text(encoding="utf-8"))["themes"]
    themes = []
    for key in COMFORT:
        p = palettes[key]
        themes.append({
            "id": f"totominal-{key}", "name": f"Totominal {p['name']}",
            "background": p["bg"], "foreground": p["fg"], "cursor": p["acc"],
            "cursorText": p["bg"], "selectionBackground": p["sel"], "selectionForeground": p["fg"],
            "accent": p["acc"], "separator": p["sep"], "ansi": p["ansi"],
        })
    return themes + [VIOLET]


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
    themes = own()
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
