#!/usr/bin/env python3
"""Turns xcodebuild logs and result bundles into a summary and named screenshots."""
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys

work, results = (pathlib.Path(p) for p in sys.argv[1:3])
commit = os.environ.get("GITHUB_SHA", "local")[:7]
(results / "screenshots").mkdir(parents=True, exist_ok=True)


def tool(*args):
    done = subprocess.run(["xcrun", "xcresulttool", *args], capture_output=True, text=True)
    if done.returncode:
        print(done.stderr[-2000:])
    return done.stdout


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


summary = [f"# Simulator run at {commit}", ""]
index = [f"# Screenshots at {commit}", ""]
errors = []

for log in sorted((work / "logs").glob("*.log")):
    text = log.read_text(errors="replace")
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
    passed = sum(1 for _, result, _ in found if result == "Passed")
    skipped = sum(1 for _, result, _ in found if result == "Skipped")
    summary.append(f"## {label}: {passed} of {len(found)} passed, {skipped} skipped")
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
            if source.suffix.lower() != ".png" or not source.is_file():
                continue
            human = attachment.get("suggestedHumanReadableName", source.name)
            name = re.sub(r"(_\d+)?_[0-9A-Fa-f-]{36}(\.png)?$", "", pathlib.Path(human).name)
            name = re.sub(r"\.png$", "", name)
            if attachment.get("isAssociatedWithFailure"):
                name = "failure-" + identifier.replace("/", "-").replace("()", "")
            elif not re.fullmatch(r"[a-z0-9-]+", name):
                continue
            target = f"{label}-{name}.png"
            shutil.copyfile(source, results / "screenshots" / target)
            index.append(f"- {target}: {label}, {name.replace('-', ' ')}, commit {commit}, {identifier} {result}")

(results / "summary.md").write_text("\n".join(summary) + "\n")
(results / "errors.txt").write_text("\n".join(errors) + "\n")
(results / "screenshots" / "index.md").write_text("\n".join(index) + "\n")
print("\n".join(summary))
print("\n".join(errors[:200]))
