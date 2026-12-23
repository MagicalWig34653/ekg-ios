#!/bin/bash
# iPhone app E2E: own simulator, UI tests in light and dark, then verify the exported files.
# Screenshots go to docs/bilder/iphone/. Needs xcodegen.
# EKG_DERIVED_DATA, EKG_SHOTS_DIR: other folders for the build and the screenshots.
# Usage: sim-sperre.py -- sparsam tools/ios-e2e.sh [-only-testing:EKGUITests/E2ETests/testName …]
set -eu
cd "$(dirname "$0")/.."
ROOT="$PWD"
[ -f karoo/settings.gradle.kts ] || { echo "Submodule missing: git submodule update --init" >&2; exit 1; }
. tools/java-home.sh
(cd ios && xcodegen generate -q)
# newest installed iOS runtime, preferring the iPhone 17e the screenshots were made on
read -r DEVICE RUNTIME < <(xcrun simctl list -j runtimes | python3 -I -c '
import json, sys
runtime = max((r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"] == "iOS"),
              key=lambda r: [int(p) for p in r["version"].split(".")])
types = [d["identifier"] for d in runtime["supportedDeviceTypes"] if d["productFamily"] == "iPhone"]
preferred = [t for t in types if t.endswith("iPhone-17e")]
print((preferred or types[-1:])[0], runtime["identifier"])')
UDID=$(xcrun simctl create "EKG E2E $$" "$DEVICE" "$RUNTIME")
trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; xcrun simctl delete "$UDID"' EXIT
status=0
TEST_RUNNER_SHOTS_DIR="${EKG_SHOTS_DIR:-$ROOT/docs/bilder/iphone}" xcodebuild test -project ios/EKG.xcodeproj -scheme EKG \
  -destination "id=$UDID" -derivedDataPath "${EKG_DERIVED_DATA:-ios/build/dd}" -collect-test-diagnostics never \
  -parallel-testing-enabled NO "$@" || status=$?

# every export in the app's documents folder must match its checksum and be readable as EDF+
xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
if DATA=$(xcrun simctl get_app_container "$UDID" de.linolaske.ekg data 2>/dev/null); then
  n=0
  for sums in "$DATA"/Documents/*.sha256; do
    [ -e "$sums" ] || break
    base="${sums%.sha256}"
    (cd "$DATA/Documents" && shasum -a 256 -c "$sums") || status=1
    [ "$(head -c 8 "$base.edf")" = "0       " ] || { echo "not an EDF file: $base.edf"; status=1; }
    echo "$(basename "$base"): $(($(wc -l < "$base.csv") - 1)) samples, $(grep -c '^marker,' "$base.ereignisse.csv") markers"
    n=$((n + 1))
  done
  echo "Exports verified: $n"
  [ "$n" -gt 0 ] || [ "$#" -gt 0 ] || status=1
else
  echo "App not installed"; status=1
fi
exit $status
