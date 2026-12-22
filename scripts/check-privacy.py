#!/usr/bin/env python3
"""Fails if the app binary uses a "required reason" API that its privacy manifest omits.

usage: check-privacy.py BINARY MANIFEST     (reads symbols with `nm -u`)
"""
import pathlib
import plistlib
import subprocess
import sys

PREFIX = "NSPrivacyAccessedAPICategory"
CATEGORIES = {
    "FileTimestamp": {
        "_stat", "_fstat", "_lstat", "_fstatat", "_getattrlist", "_getattrlistbulk", "_fgetattrlist",
        "_getattrlistat", "_NSFileCreationDate", "_NSFileModificationDate",
        "_NSURLContentModificationDateKey", "_NSURLCreationDateKey"},
    "SystemBootTime": {"_mach_absolute_time"},
    "DiskSpace": {
        "_statfs", "_statvfs", "_fstatfs", "_fstatvfs", "_NSFileSystemFreeSize", "_NSFileSystemSize",
        "_NSURLVolumeAvailableCapacityKey", "_NSURLVolumeAvailableCapacityForImportantUsageKey",
        "_NSURLVolumeAvailableCapacityForOpportunisticUsageKey", "_NSURLVolumeTotalCapacityKey"},
    "UserDefaults": {"_OBJC_CLASS_$_NSUserDefaults"},
}


def used_categories(nm_output):
    symbols = set()
    for line in nm_output.splitlines():
        if line.strip():
            symbols.add(line.split()[-1].split("$INODE64")[0])
    return {name: sorted(symbols & wanted) for name, wanted in CATEGORIES.items() if symbols & wanted}


def declared_categories(manifest):
    data = plistlib.loads(pathlib.Path(manifest).read_bytes())
    return {entry["NSPrivacyAccessedAPIType"].removeprefix(PREFIX)
            for entry in data.get("NSPrivacyAccessedAPITypes", [])
            if entry.get("NSPrivacyAccessedAPITypeReasons")}


def main():
    binary, manifest = sys.argv[1:3]
    listing = subprocess.run(["nm", "-u", binary], capture_output=True, text=True, check=True).stdout
    used, declared = used_categories(listing), declared_categories(manifest)
    for name, symbols in used.items():
        print(f"{name}: {', '.join(symbols)} ({'declared' if name in declared else 'NOT DECLARED'})")
    missing = sorted(set(used) - declared)
    if missing:
        raise SystemExit(f"the privacy manifest is missing: {', '.join(missing)}")


if __name__ == "__main__":
    main()
