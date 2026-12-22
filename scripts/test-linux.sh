#!/usr/bin/env bash
# Runs every package test, including SSH against throwaway localhost servers.
# Set TOTOMINAL_AUTHNONE_BIN to also test Tailscale-style "none" sign-in (see CONTRIBUTING),
# and TOTOMINAL_PASSWORD_BIN to test password sign-in.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
dir=$(mktemp -d "${TMPDIR:-/tmp}/totominal-test.XXXXXX")
trap '"$root/scripts/test-servers.sh" stop "$dir"; rm -rf "$dir"' EXIT
"$root/scripts/test-servers.sh" start "$dir"
# shellcheck disable=SC1091
. "$dir/env"
cd "$root/Packages/TotominalKit"
swift test "$@"
