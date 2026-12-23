#!/usr/bin/env bash
# Builds the app and runs every test on iOS simulators. Used by CI on a Mac runner.
# Results, logs and screenshots land in $RESULTS (default build/results).
# TOTOMINAL_ONLY=ssh runs just the SSH UI tests, on the large iPad and the iPhone.
set -uo pipefail

only=${TOTOMINAL_ONLY:-}
selection=()
case "$only" in
"") ;;
ssh) selection=(-only-testing:TotominalUITests/SSHTests) ;;
*) echo "TOTOMINAL_ONLY must be empty or ssh, not '$only'" >&2; exit 2 ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
work=${WORK:-$root/build}
results=${RESULTS:-$work/results}
rm -rf "$results" "$work/bundles" "$work/logs"
mkdir -p "$results" "$work/logs" "$work/bundles"

# The newest installed iOS, unless SIMULATOR_OS says otherwise.
os=${SIMULATOR_OS:-$(xcrun simctl list devices available -j | python3 -I -c '
import json, re, sys
versions = [tuple(int(n) for n in m.group(1).split("-"))
            for name, devices in json.load(sys.stdin)["devices"].items()
            if devices and (m := re.search(r"iOS-([0-9-]+)$", name))]
print(".".join(str(n) for n in max(versions)))
')}

device() {
    # Prints the first device of that iOS matching one of the patterns, tried in order.
    xcrun simctl list devices available -j | python3 -I -c '
import json, re, sys
version, patterns = sys.argv[1].replace(".", "-"), sys.argv[2:]
runtimes = json.load(sys.stdin)["devices"]
names = [d["name"] for name, devices in runtimes.items() if name.endswith("iOS-" + version) for d in devices]
for pattern in patterns:
    for name in names:
        if re.search(pattern, name):
            print(name)
            raise SystemExit
' "$os" "$@"
}

ipad=$(device '^iPad Pro 13-inch' '^iPad Pro' '^iPad')
mini=$(device '^iPad mini')
# A 6.3-inch iPhone gives the App Store's 1206 x 2622 screenshots.
iphone=$(device '^iPhone [0-9]+ Pro$' '^iPhone.*Pro' '^iPhone')
xcrun simctl list devices available > "$results/devices.txt"
echo "iOS $os / iPad: $ipad / small iPad: ${mini:-none} / iPhone: ${iphone:-none}" | tee "$results/destinations.txt"

servers="$work/ssh"
rm -rf "$servers"
"$root/scripts/test-servers.sh" start "$servers"
trap '"$root/scripts/test-servers.sh" stop "$servers"' EXIT
# shellcheck disable=SC1091
. "$servers/env"
# The test runner inside the simulator sees variables with this prefix, without it.
# A missing server must fail here, never skip.
export TEST_RUNNER_TOTOMINAL_REQUIRE_SERVERS=1
export TEST_RUNNER_TOTOMINAL_SSHD_PORT="$TOTOMINAL_SSHD_PORT"
export TEST_RUNNER_TOTOMINAL_SSHD_DIR="$TOTOMINAL_SSHD_DIR"
export TEST_RUNNER_TOTOMINAL_SSHD_USER="$TOTOMINAL_SSHD_USER"
export TEST_RUNNER_TOTOMINAL_NONE_PORT="${TOTOMINAL_NONE_PORT:-}"
export TEST_RUNNER_TOTOMINAL_PASSWORD_PORT="${TOTOMINAL_PASSWORD_PORT:-}"
export TEST_RUNNER_TOTOMINAL_PASSWORD="${TOTOMINAL_PASSWORD:-}"

status=0
common=(-skipPackagePluginValidation -derivedDataPath "$work/derived"
    -test-timeouts-enabled YES -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 600)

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

release_build() {
    # A Release build for a real device finds archive-only problems, and must hold no test hooks.
    # Each hook carries one of these strings; the key probe's is "totominal-ui-test-keys-probe".
    echo "=== release build"
    if xcodebuild build -project "$root/Totominal.xcodeproj" -scheme Totominal -configuration Release \
        -destination 'generic/platform=iOS' -skipPackagePluginValidation -derivedDataPath "$work/release" \
        CODE_SIGNING_ALLOWED=NO > "$work/logs/release.log" 2>&1; then
        app="$work/release/Build/Products/Release-iphoneos/Totominal.app"
        if [ ! -f "$app/Totominal" ]; then
            echo "release exit 1: no binary at $app" | tee -a "$results/exit-codes.txt"
            status=1
        elif grep -a -q -e 'ui-test' -e 'TOTOMINAL_TEST' "$app/Totominal"; then
            echo "release exit 1: a test hook is in the release binary" | tee -a "$results/exit-codes.txt"
            status=1
        else
            if python3 -I "$root/scripts/check-privacy.py" "$app/Totominal" "$app/PrivacyInfo.xcprivacy" \
                > "$results/privacy-apis.txt" 2>&1; then
                echo "release exit 0, no test hooks, required-reason APIs declared" | tee -a "$results/exit-codes.txt"
            else
                echo "release exit 1: privacy manifest check failed" | tee -a "$results/exit-codes.txt"
                status=1
            fi
        fi
    else
        echo "release exit 1" | tee -a "$results/exit-codes.txt"
        status=1
    fi
}
[ -n "$only" ] || release_build

if run build "$ipad" build-for-testing; then
    run ipad-13 "$ipad" test-without-building -resultBundlePath "$work/bundles/ipad-13.xcresult" \
        ${selection[@]+"${selection[@]}"}
    if [ -n "$iphone" ]; then
        run iphone "$iphone" test-without-building -resultBundlePath "$work/bundles/iphone.xcresult" \
            ${selection[@]+"${selection[@]}"}
    else
        echo "no iPhone simulator for iOS $os" | tee -a "$results/exit-codes.txt"
        status=1
    fi
    if [ -n "$mini" ] && [ -z "$only" ]; then
        run ipad-mini "$mini" test-without-building -resultBundlePath "$work/bundles/ipad-mini.xcresult" \
            -only-testing:TotominalUITests/PracticeShellTests
    fi
fi

package_tests() {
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
}
[ -n "$only" ] || package_tests

python3 -I "$root/scripts/ci-report.py" "$work" "$results" || status=1
exit $status
