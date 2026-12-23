#!/bin/zsh
# usage: scripts/record-promo.sh SIMULATOR-UDID NAME [TEST...]
# Films the simulator while PromoVideoTests drives the app. Build for testing first.
# Writes build/promo/NAME/TEST.mov, its start time and a log with the PROMO marks to cut at.
# The start of a film shows the simulator's Home Screen: always cut it off.
cd "${0:h}/.." || exit 1
udid=$1
out=build/promo/$2
tests=(${@:3})
(( $#tests )) || tests=(test1Suggestions test2Panes test3Assistant test4Themes test5Setup)
mkdir -p $out
xcrun simctl bootstatus $udid -b > /dev/null
xcrun simctl status_bar $udid override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
for test in $tests; do
  rm -rf $out/$test.xcresult $out/$test.mov
  xcrun simctl io $udid recordVideo --codec=h264 --force $out/$test.mov 2> $out/$test.rec &
  recorder=$!
  # A recorder left running would keep the simulator from being filmed again.
  trap 'kill -INT $recorder; wait $recorder; exit 1' INT TERM
  for i in {1..100}; do grep -q "Recording started" $out/$test.rec && break; sleep 0.1; done
  python3 -c 'import time; print(time.time())' > $out/$test.start
  TEST_RUNNER_TOTOMINAL_PROMO=1 xcodebuild test-without-building -project Totominal.xcodeproj -scheme Totominal \
    -destination "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO \
    -only-testing:TotominalUITests/PromoVideoTests/$test -resultBundlePath $out/$test.xcresult > $out/$test.log 2>&1
  kill -INT $recorder
  wait $recorder
  trap - INT TERM
  echo "$test $(grep -E '^Test Case.*(passed|failed)' $out/$test.log | tail -1 | sed 's/.*\]. //')"
  grep -E "PROMO|error: -" $out/$test.log | cut -c1-200
done
echo "filmed"
