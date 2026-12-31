#!/bin/bash
# iPhone app E2E: own simulator, UI tests, then verify the exported files. Needs xcodegen.
# EKG_LOOK: light (default) or dark. EKG_NIGHT=1: also the ten-hour run (testTenHourNight). EKG_SHOTS_DIR, EKG_DERIVED_DATA: other folders for screenshots and build.
# Usage: tools/ios-e2e.sh [-only-testing:EKGUITests/E2ETests/testName …]
set -eu
cd "$(dirname "$0")/.."
ROOT="$PWD"
[ -f karoo/settings.gradle.kts ] || { echo "Submodule missing: git submodule update --init" >&2; exit 1; }
(cd ios && xcodegen generate -q)

needs_karoo_demo() {
  [ "$#" -gt 0 ] || return 0
  for selector in "$@"; do
    case "$selector" in
      -only-testing:EKGUITests/E2ETests|-only-testing:EKGUITests/E2ETests/*|\
      -only-testing:EKGUITests/LivePaperTests|-only-testing:EKGUITests/LivePaperTests/*|\
      -only-testing:EKGUITests/HapticsTests|-only-testing:EKGUITests/HapticsTests/*) ;;
      *) return 0 ;;
    esac
  done
  return 1
}

WORK=$(mktemp -d)
KAROO=
UDID=
cleanup() {
  if [ -n "$KAROO" ]; then
    kill "$KAROO" 2>/dev/null || true
  fi
  rm -r "$WORK"
  # a GitHub runner is thrown away afterwards: nothing to tidy up there, and it costs up to minutes
  if [ -n "$UDID" ] && [ -z "${GITHUB_ACTIONS:-}" ]; then
    xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
    xcrun simctl delete "$UDID"
  fi
}
trap cleanup EXIT

KAROO_CONTROL=
if needs_karoo_demo "$@"; then
  # KarooTests use the real server with sample data, on 127.0.0.1 only.
  . tools/java-home.sh
  karoo/gradlew -p . -q :transfer:demoClasspath > "$WORK/classpath"
  "$JAVA_HOME/bin/java" -cp "$(tail -1 "$WORK/classpath")" ekg.transfer.DemoKarooKt "$WORK/karoo" > "$WORK/control" &
  KAROO=$!
  for _ in $(seq 100); do [ -s "$WORK/control" ] && break; sleep 0.1; done
  KAROO_CONTROL=$(cut -d" " -f2 "$WORK/control")
fi

# Newest installed iOS with an iPhone 17e, the device of the screenshots. The same iOS can be installed twice, once only
# for another device, so runtimes without it come last.
read -r DEVICE RUNTIME < <(xcrun simctl list -j runtimes | python3 -I -c '
import json, sys
def phones(r): return [d["identifier"] for d in r["supportedDeviceTypes"] if d["productFamily"] == "iPhone"]
def preferred(r): return [t for t in phones(r) if t.endswith("iPhone-17e")]
runtime = max((r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["platform"] == "iOS" and phones(r)),
              key=lambda r: (bool(preferred(r)), [int(p) for p in r["version"].split(".")]))
print((preferred(runtime) or phones(runtime)[-1:])[0], runtime["identifier"])')
echo "Simulator: $DEVICE, $RUNTIME, look: ${EKG_LOOK:-light}"
UDID=$(xcrun simctl create "EKG E2E $$" "$DEVICE" "$RUNTIME")
status=0
DD="${EKG_DERIVED_DATA:-ios/build/dd}"
# Build first, boot afterwards: a freshly created simulator takes all three cores of a GitHub runner for minutes, and a
# build next to it takes several times as long (docs/entscheidungen.md, 28.12.2026).
# The "Seconds until …" lines give the time since the start of the script.
echo "Seconds until build: $SECONDS"
xcodebuild build-for-testing -project ios/EKG.xcodeproj -scheme EKG -derivedDataPath "$DD" -parallel-testing-enabled NO \
  -destination "generic/platform=iOS Simulator" "ARCHS=$(uname -m)" "$@"
# Tests start from the newest built bundle: with -project, xcodebuild resolves the packages a second time, which took
# three minutes on a busy runner (run 52129742008).
# shellcheck disable=SC2012 # file names written by Xcode
XCTESTRUN=$(ls -t "$DD"/Build/Products/*.xctestrun | head -1)
echo "Seconds until boot: $SECONDS"
xcrun simctl bootstatus "$UDID" -b >/dev/null
echo "Seconds until tests: $SECONDS"
TEST_RUNNER_NIGHT="${EKG_NIGHT:-}" TEST_RUNNER_LOOK="${EKG_LOOK:-light}" TEST_RUNNER_KAROO_CONTROL="$KAROO_CONTROL" TEST_RUNNER_SHOTS_DIR="${EKG_SHOTS_DIR:-$ROOT/ios/build/shots}" \
  xcodebuild test-without-building -xctestrun "$XCTESTRUN" -parallel-testing-enabled NO -destination "id=$UDID" -collect-test-diagnostics never "$@" || status=$?
echo "Seconds until checks: $SECONDS"

# every export in the app's documents folder must match its checksum and be readable as EDF+
if DATA=$(xcrun simctl get_app_container "$UDID" de.linolaske.ekg data 2>/dev/null); then
  n=0
  for sums in "$DATA"/Documents/*.sha256; do
    [ -e "$sums" ] || break
    base="${sums%.sha256}"
    (cd "$DATA/Documents" && shasum -a 256 -c "$sums") || status=1
    [ "$(head -c 8 "$base.edf")" = "0       " ] || { echo "not an EDF file: $base.edf"; status=1; }
    # the files name the iPhone and its marker key, not the Karoo
    head -c 168 "$base.edf" | tail -c 80 | grep -q ' X X iPhone-EKG *$' || { echo "EDF header does not name the iPhone: $base.edf"; status=1; }
    ! grep '^marker,' "$base.ereignisse.csv" | grep -qv ',Marker-Taste$' || { echo "marker not named Marker-Taste: $base"; status=1; }
    ! LC_ALL=C grep -aqE 'Karoo|Feldtaste' "$base.edf" "$base.ereignisse.csv" || { echo "export names the Karoo: $base"; status=1; }
    [ "$(head -c 4 "$base.pdf")" = "%PDF" ] || { echo "no PDF report: $base.pdf"; status=1; }
    cp "$base.pdf" "${EKG_SHOTS_DIR:-$ROOT/ios/build/shots}/" 2>/dev/null || true # for review, next to the pictures
    echo "$(basename "$base"): $(($(wc -l < "$base.csv") - 1)) samples, $(grep -c '^marker,' "$base.ereignisse.csv") markers"
    n=$((n + 1))
  done
  echo "Exports verified: $n"
  # the exported files (sample data) go next to the screenshots, so a CI run can show them
  if [ "$n" -gt 0 ]; then
    out="${EKG_SHOTS_DIR:-$ROOT/ios/build/shots}/export-${EKG_LOOK:-light}"
    mkdir -p "$out" && cp "$DATA"/Documents/*.edf "$DATA"/Documents/*.ereignisse.csv "$out"/
  fi
  [ "$n" -gt 0 ] || [ "$#" -gt 0 ] || status=1
  # the built app carries its icon in all three looks of the home screen
  APP=$(xcrun simctl get_app_container "$UDID" de.linolaske.ekg app)
  [ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIcons:CFBundlePrimaryIcon:CFBundleIconName" "$APP/Info.plist")" = AppIcon ] ||
    { echo "Info.plist does not name AppIcon"; status=1; }
  xcrun assetutil --info "$APP/Assets.car" | python3 -I -c '
import json, sys
looks = {e.get("Appearance", "standard") for e in json.load(sys.stdin) if e.get("AssetType") == "Icon Image" and e["Name"] == "AppIcon"}
print("App icon looks:", ", ".join(sorted(looks)))
sys.exit(not {"standard", "UIAppearanceDark", "ISAppearanceTintable"} <= looks)' || status=1
else
  echo "App not installed"; status=1
fi
exit $status
