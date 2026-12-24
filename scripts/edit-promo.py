#!/usr/bin/env python3
"""Makes the App Store pictures and previews and the intro videos.

usage: scripts/edit-promo.py FONT.ttf OUT [name...]     (needs ffmpeg, Pillow and numpy)

The films come from scripts/record-promo.sh. The stills come from StoreScreenshotTests, saved
as build/promo/stills/DEVICE/NAME.png. App Store previews show only the app, with words over
it. The pictures and the intros add a device, and the intros a title and an end card. The
music is made here from sine waves, so nobody else has rights in it.
"""
import pathlib
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageOps

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILMS = ROOT / "build/promo"
FPS = 30
CREAM, INK, DUSK, CORAL = (251, 244, 231), (18, 34, 49), (13, 25, 37), (255, 122, 69)
SETUP = "test5Setup"  # only in the intros: previews may last 30 seconds at most
FADE = 0.4  # seconds between scenes

font_path, out_dir = sys.argv[1], pathlib.Path(sys.argv[2])
wanted = sys.argv[3:]
out_dir.mkdir(parents=True, exist_ok=True)


def font(size):
    return ImageFont.truetype(font_path, size)


def marks(device, test):
    """Seconds into the film of each mark."""
    start = float((FILMS / device / f"{test}.start").read_text())
    found = {}
    for line in (FILMS / device / f"{test}.log").read_text().splitlines():
        if line.startswith("PROMO "):
            _, when, name = line.split()
            found[name] = float(when) - start
    return found


def size_of(path):
    probe = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "stream=width,height", "-of", "csv=p=0", str(path)],
        capture_output=True, text=True, check=True).stdout.strip().split(",")
    return int(probe[0]), int(probe[1])


def decoded(path, begin, end, graph, size, channels):
    """The film's frames between two times, one by one."""
    w, h = size
    # Frames exist only where the screen changed, so make them regular before cutting.
    reader = subprocess.Popen(
        ["ffmpeg", "-v", "error", "-noautorotate", "-i", str(path), "-vf", f"fps={FPS},trim={begin}:{end},{graph}",
         "-f", "rawvideo", "-pix_fmt", "rgb24" if channels == 3 else "gray", "-"], stdout=subprocess.PIPE)
    length = w * h * channels
    while len(raw := reader.stdout.read(length)) == length:
        yield np.frombuffer(raw, np.uint8).reshape((h, w, channels) if channels > 1 else (h, w))
    if reader.wait():
        raise SystemExit(f"can't read {path}")


def chosen(path, begin, end, wanted):
    """Which frames to show: all where something happens, and as much of the pauses as fits."""
    width, height = size_of(path)
    small = (320, round(320 * height / width / 2) * 2)
    before, moving = None, []
    touched = np.full((small[1], small[0]), -999)  # when each spot last changed
    for number, frame in enumerate(decoded(path, begin, end, f"scale={small[0]}:{small[1]}", small, 1)):
        frame = frame.astype(np.int16)
        changed = np.zeros(touched.shape, bool) if before is None else np.abs(frame - before) > 10
        # A blinking cursor or a progress wheel keeps changing the same few spots.
        new = changed & (number - touched > 45)
        moving.append(new.sum() > 12 or changed.mean() > 0.01)
        touched[changed] = number
        before = frame
    moving = np.convolve(moving, np.ones(7), "same") > 0
    for hold in range(45, 3, -1):  # frames kept at each end of a pause
        keep, i = [], 0
        while i < len(moving):
            j = i
            while j < len(moving) and moving[j] == moving[i]:
                j += 1
            run = list(range(i, j))
            keep += run if moving[i] or len(run) <= 2 * hold else run[:hold] + run[-hold:]
            i = j
        if len(keep) <= wanted * 1.12:
            break
    speed = len(keep) / wanted
    print(f"  {path.parent.name} {path.stem}: {len(moving) / FPS:.1f} s, pauses {2 * hold / FPS:.1f} s, speed {speed:.2f}")
    return [keep[min(int(i * speed), len(keep) - 1)] for i in range(wanted)]


def frames(device, test, begin, end, seconds, size):
    """The film between two times, cut to `seconds`. Kept on disk, since it is large."""
    path = FILMS / device / f"{test}.mov"
    width, height = size_of(path)
    # An iPad on its side is filmed upright, and only some films say so.
    turn = "transpose=2," if device == "ipad" and height > width else ""
    w, h = size
    order = chosen(path, begin, end, round(seconds * FPS))
    clip = np.memmap(tempfile.TemporaryFile(), np.uint8, "w+", shape=(len(order), h, w, 3))
    places = {}
    for place, number in enumerate(order):
        places.setdefault(number, []).append(place)
    graph = f"{turn}scale={w}:{h}:force_original_aspect_ratio=increase:flags=lanczos,crop={w}:{h}"
    for number, frame in enumerate(decoded(path, begin, end, graph, size, 3)):
        for place in places.pop(number, []):
            clip[place] = frame
    if places:
        raise SystemExit(f"{test}: {len(places)} frames missing")
    return clip, len(order)


def ease(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def rounded(size, radius):
    """One radius, or two: for the left corners and for the right."""
    w, h = size[0] * 2, size[1] * 2
    mask = Image.new("L", (w, h), 0)
    left, right = radius if isinstance(radius, tuple) else (radius, radius)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((0, 0, w // 2, h - 1), left * 2, fill=255, corners=(True, False, False, True))
    draw.rounded_rectangle((w // 2, 0, w - 1, h - 1), right * 2, fill=255, corners=(False, True, True, False))
    return mask.resize(size, Image.LANCZOS)


def pill(text, size):
    """Words on a label that shows up on light and on dark themes."""
    face = font(size)
    box = face.getbbox(text)
    w, h = box[2] - box[0] + size * 2, round(size * 2.1)
    label = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    label.paste(Image.new("RGBA", (w, h), CORAL + (255,)), (0, 0), rounded((w, h), h // 2))
    ImageDraw.Draw(label).text((w // 2, h // 2), text, font=face, fill=INK, anchor="mm")
    return label


def blend(canvas, layer, at, opacity=1.0):
    if opacity <= 0:
        return
    if opacity < 1:
        layer = layer.copy()
        layer.putalpha(layer.getchannel("A").point(lambda a: round(a * opacity)))
    canvas.paste(layer, at, layer)


def background(size, ground=DUSK, warm=(96, 58, 44)):
    """One colour, with a warm glow from one corner."""
    w, h = size
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    glow = np.exp(-(((x - w * 0.9) / (w * 0.7)) ** 2 + ((y - h * 0.05) / (h * 0.75)) ** 2))[..., None]
    base = np.array(ground, np.float32) * (1 - glow * 0.5) + np.array(warm, np.float32) * glow * 0.5
    noise = np.random.default_rng(1).uniform(-1, 1, (h, w, 1))  # hides banding
    return Image.fromarray(np.clip(base + noise, 0, 255).astype(np.uint8))


# What each scene shows: film, first and last mark (with an offset), length, words with their
# line breaks, and the part of the screen the wide film moves closer to (left, top, width), with
# another top and the second at which it moves there, if what it shows moves.
SCENES = {
    "ipad": [
        ("test1Suggestions", ("suggestions", 0.3), ("end", -0.35), 8.0,
         "Type less.\nIt finishes\nyour commands.", (0.2, 0.0, 0.7)),
        ("test2Panes", ("panes", 0.2), ("end", -0.35), 7.6, "Work\nside by side.", None),
        ("test3Assistant", ("assistant", 0.2), ("end", -0.35), 8.4,
         "Ask in your\nown words,\non your device.", (0.2, 0.0, 0.6, 0.4, 4.7)),
        (SETUP, ("setup", 0.6), ("end", -0.35), 7.6, "Add a\ncomputer,\nstep by step.", (0.14, 0.1, 0.72)),
        ("test4Themes", ("themes", 0.1), ("end", -0.35), 6.6,
         "Comfortable\ncolours, day\nto evening.", (0.13, 0.13, 0.74)),
    ],
    "iphone": [
        ("test1Suggestions", ("suggestions", 0.3), ("end", -0.35), 8.0, "It finishes\nyour commands.", None),
        ("test2Panes", ("panes", 0.2), ("end", -0.35), 7.0, "Many computers,\nin tabs.", None),
        ("test3Assistant", ("assistant", 0.2), ("end", -0.35), 8.4, "Ask in your\nown words.", None),
        (SETUP, ("setup", 0.6), ("end", -0.35), 7.6, "Add a computer,\nstep by step.", None),
        ("test4Themes", ("themes", 0.1), ("end", -0.35), 6.6, "Colours for day\nand evening.", None),
    ],
}


def scenes(device, size, leaving_out=None, lengths=None):
    for number, (test, (first, a), (last, b), seconds, words, closer) in enumerate(SCENES[device]):
        if test == leaving_out:
            continue
        if lengths:
            # A move to another part of the screen keeps its place in the shorter scene.
            if closer and len(closer) > 3:
                closer = closer[:4] + (closer[4] * lengths[number] / seconds,)
            seconds = lengths[number]
        at = marks(device, test)
        clip, count = frames(device, test, at[first] + a, at[last] + b, seconds, size)
        yield clip, count, words, closer


def music(seconds):
    """A quiet pad with soft plucks: C, A minor, F, G, one bar each."""
    rate = 48_000
    t = np.arange(int(seconds * rate)) / rate
    left, right = np.zeros_like(t), np.zeros_like(t)
    note = lambda n: 440 * 2 ** ((n - 69) / 12)
    chords = [(48, 64, 67, 71, 74), (45, 60, 64, 67, 71), (41, 57, 60, 64, 67), (43, 59, 62, 67, 69)]
    bar = 60 / 84 * 4
    index = 0
    while index * bar < seconds:
        chord, begin = chords[index % 4], index * bar
        local = t - begin
        shape = np.clip(local / 1.2, 0, 1) * np.clip((bar + 1.2 - local) / 1.2, 0, 1) * (local >= 0)
        for voice, n in enumerate(chord):
            for drift, side in ((0.9985, left), (1.0015, right)):
                wave = np.sin(2 * np.pi * note(n) * drift * t) + 0.18 * np.sin(4 * np.pi * note(n) * drift * t)
                side += 0.055 * wave * shape
        for step, n in enumerate((chord[1], chord[3], chord[2], chord[4], chord[3], chord[2], chord[4], chord[1])):
            begun = t - (begin + step * bar / 8)
            pluck = np.where(begun >= 0, np.exp(-np.maximum(begun, 0) * 4.2), 0) * np.clip(begun / 0.006, 0, 1)
            wave = np.sin(2 * np.pi * note(n + 12) * t) * pluck * 0.10
            pan = 0.5 + 0.3 * np.sin(step * 1.7)
            left += wave * (1 - pan)
            right += wave * pan
        index += 1
    both = np.stack([left, right], 1)
    fade = np.clip(t / 0.8, 0, 1) * np.clip((seconds - t) / 1.8, 0, 1)
    both *= fade[:, None]
    both *= 0.5 / np.abs(both).max()
    return (both * 32767).astype("<i2").tobytes()


def write(name, size, stream, seconds):
    sound = out_dir / f"{name}.raw"
    sound.write_bytes(music(seconds))
    target = out_dir / f"{name}.mp4"
    encoder = subprocess.Popen(
        ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{size[0]}x{size[1]}",
         "-r", str(FPS), "-i", "-", "-f", "s16le", "-ar", "48000", "-ac", "2", "-i", str(sound),
         "-vf", "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p", "-c:v", "libx264", "-preset", "slow",
         "-crf", "17", "-profile:v", "high", "-level", "4.0", "-maxrate", "12M", "-bufsize", "24M",
         "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
         "-c:a", "aac", "-b:a", "256k", "-af", "loudnorm=I=-20:TP=-2,aresample=48000", "-shortest",
         "-movflags", "+faststart", str(target)], stdin=subprocess.PIPE)
    count = 0
    for picture in stream:
        encoder.stdin.write(np.asarray(picture, np.uint8).tobytes())
        count += 1
    encoder.stdin.close()
    if encoder.wait():
        raise SystemExit(f"{name}: ffmpeg failed")
    sound.unlink()
    print(f"{name}: {count / FPS:.1f} s, {target.stat().st_size / 1e6:.1f} MB")


def joined(parts):
    """Crossfades scenes given as (render, count). `render(i)` draws the scene's own frame i."""
    overlap = round(FADE * FPS)
    for index, (render, count) in enumerate(parts):
        begin = overlap if index else 0
        after = parts[index + 1][0] if index + 1 < len(parts) else None
        for i in range(begin, count):
            picture = render(i)
            left = count - i
            if after and left <= overlap:
                picture = Image.blend(picture, after(overlap - left), ease((overlap - left + 1) / (overlap + 1)))
            yield picture


def length(parts):
    return (sum(count for _, count in parts) - round(FADE * FPS) * (len(parts) - 1)) / FPS


def preview(name, device, size, label_size, label_y):
    parts = []
    for clip, count, words, _ in scenes(device, size, leaving_out=SETUP):
        label = pill(words.replace("\n", " "), label_size)
        assert label.width < size[0] - 40, f"too wide: {words}"

        def render(i, clip=clip, count=count, label=label):
            picture = Image.fromarray(clip[min(i, len(clip) - 1)])
            shown = ease((i / FPS - 0.4) / 0.35) * ease((count / FPS - 0.3 - i / FPS) / 0.35)
            blend(picture, label, ((size[0] - label.width) // 2, round(size[1] * label_y + (1 - shown) * 14)), shown)
            return picture

        parts.append((render, count))
    write(name, size, joined(parts), length(parts))


def card(size, lines, icon_size, big):
    """Icon and centred lines: (text, size, colour)."""
    picture = background(size)
    icon = Image.open(ROOT / "Design/Icon/AppIcon-1024.png").convert("RGB").resize((icon_size, icon_size), Image.LANCZOS)
    heights = [round(s * 1.35) for _, s, _ in lines]
    y = (size[1] - icon_size - big - sum(heights)) // 2
    picture.paste(icon, ((size[0] - icon_size) // 2, y), rounded((icon_size, icon_size), round(icon_size * 0.225)))
    y += icon_size + big
    draw = ImageDraw.Draw(picture)
    for (text, s, colour), h in zip(lines, heights):
        draw.text((size[0] // 2, y + h // 2), text, font=font(s), fill=colour, anchor="mm")
        y += h
    return picture


def still(picture, seconds):
    return (lambda i: picture), round(seconds * FPS)


def framed(clip_size, bezel, radius):
    """A dark device edge around a clip."""
    w, h = clip_size[0] + bezel * 2, clip_size[1] + bezel * 2
    edge = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    outer = tuple(r + bezel for r in radius) if isinstance(radius, tuple) else radius + bezel
    edge.paste(Image.new("RGBA", (w, h), (48, 62, 78, 255)), (0, 0), rounded((w, h), outer))
    return edge, rounded(clip_size, radius)


def closer_by(clip, i, count, region, size):
    """Frame i, moved in on a part of the screen after a moment and out again at the end."""
    picture = Image.fromarray(clip[min(i, len(clip) - 1)])
    if region:
        much = ease((i / FPS - 0.5) / 1.0) * ease((count / FPS - 0.9 - i / FPS) / 0.9)
        w, h = picture.size
        left, top, part = region[:3]
        if len(region) > 3:
            top += (region[3] - top) * ease((i / FPS - region[4]) / 0.6)
        left, top, part = left * much, top * much, (1 - part) * much
        picture = picture.resize(size, Image.BICUBIC, (left * w, top * h, (left + 1 - part) * w, (top + 1 - part) * h))
    return picture if picture.size == size else picture.resize(size, Image.LANCZOS)


# The intros cut for the App Store: a preview may last 30 seconds at most. Seconds for the title,
# each of the five scenes, and the end card.
STORE_CUT = (1.8, (6.2, 5.0, 6.6, 5.2, 4.6), 2.4)


def intro(name, device, size, clip_size, clip_at, words_at, words_size, centred, bezel, radius,
          store=False, one_line=False):
    wide = size[0] > size[1]
    unit = 1.0 if wide else 0.92
    opening = card(size, [("Totominal", round(118 * unit), CREAM),
                          ("The terminal that helps you type less", round(46 * unit), (201, 193, 179))], round(250 * unit), 46)
    # On the App Store itself, "coming to the App Store" and a web address make no sense.
    where = ([("For iPad and iPhone", round(42 * unit), (201, 193, 179))] if store else
             [("Coming to the App Store for iPad and iPhone", round(42 * unit), (201, 193, 179)),
              ("yashkeshan.com/products/totominal", round(38 * unit), CORAL)])
    closing = card(size, [("Totominal", round(104 * unit), CREAM), *where,
                          ("Recorded in the app's simulated practice shell", round(26 * unit), (150, 146, 140))],
                   round(220 * unit), 40)
    title_seconds, lengths, end_seconds = STORE_CUT if store else (2.6, None, 4.0)
    parts = [still(opening, title_seconds)]
    ground = background(size)
    edge, mask = framed(clip_size, bezel, radius)
    ground.paste(edge, (clip_at[0] - bezel, clip_at[1] - bezel), edge)
    face = font(words_size)
    # Larger than shown, so that moving closer stays sharp.
    source = (clip_size[0] * 5 // 3, clip_size[1] * 5 // 3) if wide else clip_size
    for clip, count, words, region in scenes(device, source, lengths=lengths):
        base = ground.copy()
        draw = ImageDraw.Draw(base)
        lines = [words.replace("\n", " ")] if one_line else words.split("\n")
        assert all(draw.textlength(line, font=face) < size[0] - 40 for line in lines), f"too wide: {words}"
        step = round(words_size * 1.16)
        y = words_at[1] - step * len(lines) // 2
        for line in lines:
            draw.text((words_at[0], y), line, font=face, fill=CREAM, anchor="ma" if centred else "la")
            y += step

        def render(i, clip=clip, count=count, base=base, region=region):
            picture = base.copy()
            picture.paste(closer_by(clip, i, count, region, clip_size), clip_at, mask)
            return picture

        parts.append((render, count))
    parts.append(still(closing, end_seconds))
    write(name, size, joined(parts), length(parts))


# The App Store pictures in their order: still, words, and the part of an iPad's screen to
# move closer to (left, top, width), for the pages that are small on it. Folded, an iPhone Duo
# has the words of an iPhone; unfolded those of an iPad, unless it has its own.
STILLS = [
    ("1-suggestions", {"ipad": "It finishes your commands", "iphone": "It finishes\nyour commands"}, None),
    ("2-panes", {"ipad": "Work side by side", "iphone": "Many computers,\nin tabs"}, None),
    ("3-assistant", {"ipad": "Ask in your own words", "iphone": "Ask in your\nown words"}, (0.2, 0.4, 0.6)),
    ("4-add-a-computer", {"ipad": "Add a computer, step by step", "iphone": "Add a computer,\nstep by step"},
     (0.15, 0.15, 0.7)),
    ("5-computers", {"ipad": "All your computers in one place", "iphone": "All your computers\nin one place"}, None),
    ("6-themes", {"ipad": "31 themes, light and dark", "iphone": "31 themes,\nlight and dark"}, (0.15, 0.15, 0.7)),
    ("7-evening", {"ipad": "Warmer colours in the evening", "iphone": "Warmer colours\nin the evening"}, None),
    ("8-keys", {"ipad": "Keys made on your iPad", "iphone": "Keys made\non your iPhone",
                "duo-inner": "Keys made on your iPhone"}, (0.15, 0.15, 0.7)),
]


def pictures(device, size, width, top, words_size, bezel, radius):
    """A still in a device under a few words. A light page stands on dusk and a dark one on cream."""
    folder = out_dir / device
    folder.mkdir(exist_ok=True)
    grounds = {True: (background(size), CREAM), False: (background(size, (247, 233, 209), (255, 186, 140)), INK)}
    for name, words, closer in STILLS:
        still = ImageOps.exif_transpose(Image.open(FILMS / "stills" / device / f"{name}.png")).convert("RGB")
        w, h = still.size
        light = np.asarray(still.resize((64, 64))).mean() > 128
        if closer and device == "ipad":
            left, up, part = closer
            still = still.crop((round(left * w), round(up * h), round((left + part) * w), round((up + part) * h)))
        shown = (width, round(width * h / w))
        ground, ink = grounds[light]
        picture = ground.copy()
        edge, mask = framed(shown, bezel, radius)
        at = ((size[0] - width) // 2, top)
        picture.paste(edge, (at[0] - bezel, at[1] - bezel), edge)
        picture.paste(still.resize(shown, Image.LANCZOS), at, mask)
        draw = ImageDraw.Draw(picture)
        lines = words.get(device, words["ipad" if device == "duo-inner" else "iphone"]).split("\n")
        step = round(words_size * 1.14)
        for i, line in enumerate(lines):
            y = (top - bezel) / 2 + (i - (len(lines) - 1) / 2) * step
            assert draw.textlength(line, font=font(words_size)) < size[0] - 80, f"too wide: {line}"
            draw.text((size[0] // 2, round(y + words_size * 0.05)), line, font=font(words_size), fill=ink, anchor="mm")
        picture.save(folder / f"{name}.png")
    print(f"{device}: {len(STILLS)} pictures")


JOBS = {
    "pictures-ipad": lambda: pictures("ipad", (2752, 2064), 2208, 330, 128, 20, 52),
    "pictures-iphone": lambda: pictures("iphone", (1206, 2622), 954, 446, 112, 18, 128),
    "pictures-duo-outer": lambda: pictures("duo-outer", (1398, 2034), 1092, 376, 112, 18, (19, 139)),
    "pictures-duo-inner": lambda: pictures("duo-inner", (2853, 2007), 2320, 306, 128, 20, 130),
    "app-store-ipad": lambda: preview("app-store-ipad", "ipad", (1600, 1200), 44, 0.83),
    "app-store-iphone": lambda: preview("app-store-iphone", "iphone", (886, 1920), 42, 0.92),
    "intro-wide": lambda: intro("intro-wide", "ipad", (1920, 1080), (1200, 900), (642, 90), (78, 540), 64,
                                False, 14, 26),
    "intro-tall": lambda: intro("intro-tall", "iphone", (1080, 1920), (690, 1500), (195, 330), (540, 176), 80,
                                True, 14, 84),
    "app-store-intro-ipad": lambda: intro("app-store-intro-ipad", "ipad", (1600, 1200), (1320, 990), (140, 178),
                                          (800, 82), 62, True, 14, 26, store=True, one_line=True),
    "app-store-intro-iphone": lambda: intro("app-store-intro-iphone", "iphone", (886, 1920), (690, 1500), (98, 330),
                                            (443, 176), 76, True, 14, 84, store=True),
}
for job in wanted or JOBS:
    JOBS[job]()
