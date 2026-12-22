#!/usr/bin/env bash
# Builds the app and runs every test on iOS simulators. Used by CI on a Mac runner.
# Results, logs and screenshots land in $RESULTS (default build/results).
set -uo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=${WORK:-$root/build}
results=${RESULTS:-$work/results}
os=${SIMULATOR_OS:-27.2}
rm -rf "$results"
mkdir -p "$results" "$work/logs" "$work/bundles"

device() {
    # Prints the first available device of the runtime whose name matches the pattern.
    xcrun simctl list devices available -j | python3 -I -c '
import json, re, sys
pattern, version = sys.argv[1], sys.argv[2].replace(".", "-")
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if not runtime.endswith("iOS-" + version):
        continue
    for d in devices:
        if re.search(pattern, d["name"]):
            print(d["name"])
            raise SystemExit
' "$1" "$os"
}

ipad=$(device '^iPad Pro 13-inch')
mini=$(device '^iPad mini')
iphone=$(device '^iPhone.*Pro Max')
xcrun simctl list devices available > "$results/devices.txt"
echo "iPad: $ipad / small iPad: $mini / iPhone: $iphone"

servers="$work/ssh"
rm -rf "$servers"
"$root/scripts/test-servers.sh" start "$servers"
trap '"$root/scripts/test-servers.sh" stop "$servers"' EXIT
# shellcheck disable=SC1091
. "$servers/env"
# The test runner inside the simulator sees variables with this prefix, without it.
export TEST_RUNNER_TOTOMINAL_SSHD_PORT="$TOTOMINAL_SSHD_PORT"
export TEST_RUNNER_TOTOMINAL_SSHD_DIR="$TOTOMINAL_SSHD_DIR"
export TEST_RUNNER_TOTOMINAL_SSHD_USER="$TOTOMINAL_SSHD_USER"
export TEST_RUNNER_TOTOMINAL_NONE_PORT="${TOTOMINAL_NONE_PORT:-}"

status=0
common=(-skipPackagePluginValidation -derivedDataPath "$work/derived")

run() {
    # run <label> <device name> <action> [extra xcodebuild arguments]
    local label=$1 name=$2 action=$3
    shift 3
    echo "=== $label on $name"
    xcodebuild "$action" -project "$root/Totominal.xcodeproj" -scheme Totominal \
        -destination "platform=iOS Simulator,name=$name,OS=$os" "${common[@]}" "$@" \
        > "$work/logs/$label.log" 2>&1
    local code=$?
    echo "$label exit $code" | tee -a "$results/exit-codes.txt"
    [ $code -eq 0 ] || status=1
    return $code
}

if run build "$ipad" build-for-testing; then
    run ipad-13 "$ipad" test-without-building -resultBundlePath "$work/bundles/ipad-13.xcresult"
    if [ -n "$iphone" ]; then
        run iphone "$iphone" test-without-building -resultBundlePath "$work/bundles/iphone.xcresult" \
            -only-testing:TotominalUITests/PracticeShellTests
    else
        echo "no iPhone simulator for iOS $os" | tee -a "$results/exit-codes.txt"
        status=1
    fi
    if [ -n "$mini" ]; then
        run ipad-mini "$mini" test-without-building -resultBundlePath "$work/bundles/ipad-mini.xcresult" \
            -only-testing:TotominalUITests/PracticeShellTests
    fi
fi

# The package's unit tests, on the iPad simulator.
(
    cd "$root/Packages/TotominalKit" || exit 1
    xcodebuild test -scheme TotominalKit-Package -only-testing:TotominalKitTests \
        -destination "platform=iOS Simulator,name=$ipad,OS=$os" -skipPackagePluginValidation \
        -derivedDataPath "$work/derived-kit" -resultBundlePath "$work/bundles/package.xcresult" \
        > "$work/logs/package.log" 2>&1
)
code=$?
echo "package exit $code" | tee -a "$results/exit-codes.txt"
[ $code -eq 0 ] || status=1

python3 -I "$root/scripts/ci-report.py" "$work" "$results" || status=1
exit $status
