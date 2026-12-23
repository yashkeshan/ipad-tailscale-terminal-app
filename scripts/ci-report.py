#!/usr/bin/env python3
"""Turns xcodebuild logs and result bundles into a summary and named screenshots."""
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import zlib

work, results = (pathlib.Path(p) for p in sys.argv[1:3])
commit = os.environ.get("GITHUB_SHA", "local")[:7]
(results / "screenshots").mkdir(parents=True, exist_ok=True)


def tool(*args):
    done = subprocess.run(["xcrun", "xcresulttool", *args], capture_output=True, text=True)
    if done.returncode:
        print(done.stderr[-2000:])
    return done.stdout


def without_alpha(data):
    """Rewrites an 8 or 16 bit RGBA PNG as RGB, which the App Store requires."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        return data
    position, chunks = 8, []
    while position < len(data):
        length = struct.unpack(">I", data[position:position + 4])[0]
        chunks.append((data[position + 4:position + 8], data[position + 8:position + 8 + length]))
        position += length + 12
    header = next(body for kind, body in chunks if kind == b"IHDR")
    width, height, depth, colour, compression, filtering, interlace = struct.unpack(">IIBBBBB", header)
    if colour != 6 or interlace or depth not in (8, 16):
        return data
    size = depth // 8
    pixel, stride = 4 * size, width * 4 * size
    raw = zlib.decompress(b"".join(body for kind, body in chunks if kind == b"IDAT"))
    previous, output = bytearray(stride), bytearray()
    for y in range(height):
        mode = raw[y * (stride + 1)]
        line = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            left = line[i - pixel] if i >= pixel else 0
            up = previous[i]
            corner = previous[i - pixel] if i >= pixel else 0
            if mode == 1:
                line[i] = (line[i] + left) & 255
            elif mode == 2:
                line[i] = (line[i] + up) & 255
            elif mode == 3:
                line[i] = (line[i] + (left + up) // 2) & 255
            elif mode == 4:
                p = left + up - corner
                a, b, c = abs(p - left), abs(p - up), abs(p - corner)
                line[i] = (line[i] + (left if a <= b and a <= c else up if b <= c else corner)) & 255
        previous = line
        output.append(0)
        rgb = bytearray(width * 3 * size)
        for byte in range(3 * size):
            rgb[byte::3 * size] = line[byte::pixel]
        output += rgb

    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))

    result = data[:8] + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, depth, 2, 0, 0, 0))
    # Keep the colour profile so the colours stay right.
    result += b"".join(chunk(kind, body) for kind, body in chunks if kind in (b"sRGB", b"iCCP", b"gAMA", b"cHRM", b"cICP"))
    return result + chunk(b"IDAT", zlib.compress(bytes(output), 6)) + chunk(b"IEND", b"")


def cases(node, out):
    if node.get("nodeType") == "Test Case":
        messages = []

        def collect(child):
            if child.get("nodeType") == "Failure Message":
                messages.append(child.get("name", ""))
            for grandchild in child.get("children", []):
                collect(grandchild)

        collect(node)
        out.append((node.get("nodeIdentifier", node.get("name", "?")), node.get("result", "?"), messages))
        return
    for child in node.get("children", []):
        cases(child, out)


# The results are public, so the throwaway test password is removed from every file.
secret = os.environ.get("TOTOMINAL_PASSWORD", "")


def redact(text):
    return text.replace(secret, "[redacted]") if secret else text


CRASH = r"unexpected exit|crashed|Crash:|Testing failed|Test runner|bootstrap|Lost connection"


def exit_codes():
    """The xcodebuild runs ci-simulator.sh recorded, by label."""
    file = results / "exit-codes.txt"
    text = file.read_text() if file.exists() else ""
    return {m[1]: int(m[2]) for m in re.finditer(r"^([\w-]+) exit (\d+)", text, re.MULTILINE)}


def crash_lines(label):
    log = work / "logs" / f"{label}.log"
    text = redact(log.read_text(errors="replace")) if log.exists() else ""
    found = dict.fromkeys(line.strip()[:500] for line in text.splitlines() if re.search(CRASH + r"|error:", line))
    return [f"    {line}" for line in list(found)[-30:]]


def failure_texts(bundle):
    """Failures as the bundle's summary lists them, which includes a runner that crashed."""
    try:
        report = json.loads(tool("get", "test-results", "summary", "--path", str(bundle)))
    except json.JSONDecodeError:
        return {}
    texts = {}
    for failure in report.get("testFailures", []):
        name = failure.get("testIdentifierString") or failure.get("testName") or "?"
        texts.setdefault(name, []).append(failure.get("failureText", ""))
    return texts


codes = exit_codes()
summary = [f"# Simulator run at {commit}", ""]
index = [f"# Screenshots at {commit}", ""]
errors = []

for log in sorted((work / "logs").glob("*.log")):
    text = redact(log.read_text(errors="replace"))
    found = list(dict.fromkeys(
        line for line in text.splitlines() if re.search(r"(^|\s)(error|fatal error):|\*\* .*FAILED", line)))
    if found:
        errors += [f"== {log.stem}"] + found[:150]
    (results / f"{log.stem}-tail.log").write_text("\n".join(text.splitlines()[-200:]) + "\n")

for bundle in sorted((work / "bundles").glob("*.xcresult")):
    label = bundle.stem
    try:
        tree = json.loads(tool("get", "test-results", "tests", "--path", str(bundle)))
    except json.JSONDecodeError:
        summary.append(f"## {label}: no readable results")
        continue
    found = []
    for node in tree.get("testNodes", []):
        cases(node, found)
    texts = failure_texts(bundle)
    known = {name for name, _, _ in found}
    found = [(name, result, messages or (texts.get(name, ["no failure text; see the log tail"])
                                         if result == "Failed" else []))
             for name, result, messages in found]
    found += [(name, "Failed", messages) for name, messages in texts.items() if name not in known]
    passed = sum(1 for _, result, _ in found if result == "Passed")
    skipped = sum(1 for _, result, _ in found if result == "Skipped")
    failed = sum(1 for _, result, _ in found if result == "Failed")
    code = codes.get(label, 0)
    verdict = f", {failed} FAILED" if failed else ""
    if not found or (code and not failed):
        verdict = f", RUN FAILED (xcodebuild exit {code})" if code else ", NO TESTS RAN"
    summary.append(f"## {label}: {passed} of {len(found)} passed, {skipped} skipped{verdict}")
    if not found or (code and not failed):
        summary.append("No failed test explains this: the test runner or its setup may have crashed.")
        summary += crash_lines(label)
    for name, result, messages in sorted(found):
        if label != "package" or result != "Passed":
            summary.append(f"- {result}: {name}")
        summary += [f"    {m[:1500]}" for m in messages]
    summary.append("")
    outcome = {name: result for name, result, _ in found}

    export = work / "attachments" / label
    shutil.rmtree(export, ignore_errors=True)
    export.mkdir(parents=True)
    tool("export", "attachments", "--path", str(bundle), "--output-path", str(export))
    manifest = export / "manifest.json"
    if not manifest.exists():
        continue
    for test in json.loads(manifest.read_text()):
        identifier = test.get("testIdentifier", "")
        result = outcome.get(identifier, "?")
        for attachment in test.get("attachments", []):
            source = export / attachment.get("exportedFileName", "")
            if not source.is_file():
                continue
            if attachment.get("suggestedHumanReadableName", "").startswith("note-"):
                summary.append(f"Note from {label}: " + redact(source.read_text(errors="replace")).strip())
                continue
            if source.suffix.lower() != ".png":
                continue
            human = attachment.get("suggestedHumanReadableName", source.name)
            name = re.sub(r"(_\d+)?_[0-9A-Fa-f-]{36}(\.png)?$", "", pathlib.Path(human).name)
            name = re.sub(r"\.png$", "", name)
            if attachment.get("isAssociatedWithFailure"):
                name = "failure-" + identifier.replace("/", "-").replace("()", "")
            elif not re.fullmatch(r"[a-z0-9-]+", name):
                continue
            if name.startswith("store-"):
                if label not in ("ipad-13", "iphone"):
                    continue
                target = f"store-{label.split('-')[0]}-{name[len('store-'):]}.png"
                image = without_alpha(source.read_bytes())
                (results / "screenshots" / target).write_bytes(image)
                width, height = struct.unpack(">II", image[16:24])
                index.append(f"- {target}: {label}, {width} x {height}, commit {commit}, {identifier} {result}")
                continue
            target = f"{label}-{name}.png"
            shutil.copyfile(source, results / "screenshots" / target)
            index.append(f"- {target}: {label}, {name.replace('-', ' ')}, commit {commit}, {identifier} {result}")

# A run that left no results at all must not look like one with nothing to report.
bundles = {bundle.stem for bundle in (work / "bundles").glob("*.xcresult")}
for label, code in codes.items():
    if code and label not in bundles and label != "release":
        summary += [f"## {label}: RUN FAILED (xcodebuild exit {code}), no results", *crash_lines(label), ""]

(results / "summary.md").write_text(redact("\n".join(summary)) + "\n")
(results / "errors.txt").write_text("\n".join(errors) + "\n")
(results / "screenshots" / "index.md").write_text("\n".join(index) + "\n")
print(redact("\n".join(summary)))  # the job log is public too
print("\n".join(errors[:200]))
