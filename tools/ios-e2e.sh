#!/bin/bash
# iPhone app E2E: own simulator, UI tests, then verify the exported files. Needs xcodegen.
# EKG_LOOK: light (default) or dark. EKG_SHOTS_DIR, EKG_DERIVED_DATA: other folders for screenshots and build.
# Usage: tools/ios-e2e.sh [-only-testing:EKGUITests/E2ETests/testName …]
set -eu
cd "$(dirname "$0")/.."
ROOT="$PWD"
[ -f karoo/settings.gradle.kts ] || { echo "Submodule missing: git submodule update --init" >&2; exit 1; }
. tools/java-home.sh
(cd ios && xcodegen generate -q)
# the Karoo for KarooTests: the real server with sample data, on 127.0.0.1 only
WORK=$(mktemp -d)
karoo/gradlew -p . -q :transfer:demoClasspath > "$WORK/classpath" # the first build takes minutes on a fresh machine
"$JAVA_HOME/bin/java" -cp "$(tail -1 "$WORK/classpath")" ekg.transfer.DemoKarooKt "$WORK/karoo" > "$WORK/control" &
KAROO=$!
trap 'kill $KAROO; rm -r "$WORK"' EXIT
for _ in $(seq 100); do [ -s "$WORK/control" ] && break; sleep 0.1; done
KAROO_CONTROL=$(cut -d" " -f2 "$WORK/control")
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
trap 'kill $KAROO; rm -r "$WORK"; xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; xcrun simctl delete "$UDID"' EXIT
# the first start takes minutes on a small machine: build meanwhile, but do not test before it is done
# (bootstatus -b boots and waits; a plain boot call blocks for minutes itself)
xcrun simctl bootstatus "$UDID" -b >/dev/null &
BOOT=$!
status=0
run_xcodebuild() {
  xcodebuild "$@" -project ios/EKG.xcodeproj -scheme EKG -destination "id=$UDID" \
    -derivedDataPath "${EKG_DERIVED_DATA:-ios/build/dd}" -parallel-testing-enabled NO
}
ui_tests() {
  TEST_RUNNER_LOOK="${EKG_LOOK:-light}" TEST_RUNNER_KAROO_CONTROL="$KAROO_CONTROL" TEST_RUNNER_SHOTS_DIR="${EKG_SHOTS_DIR:-$ROOT/ios/build/shots}" \
    run_xcodebuild test-without-building -collect-test-diagnostics never "$@" || status=$?
}
run_xcodebuild build-for-testing "$@"
wait "$BOOT"
if [ "$#" -gt 0 ]; then
  ui_tests "$@"
else
  # iOS asks about notifications once per installation: the flow that says no runs first, then the app is removed
  DENIED=EKGUITests/E2ETests/testLockScreenShowsTheRecordingAndItsKeysWork
  ui_tests -only-testing:$DENIED
  xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
  xcrun simctl uninstall "$UDID" de.linolaske.ekg
  ui_tests -skip-testing:$DENIED
fi

# every export in the app's documents folder must match its checksum and be readable as EDF+
xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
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
# after a failure the app's and the intent service's log goes next to the screenshots: a key of the lock screen that
# did nothing can only be explained with it
if [ "$status" -ne 0 ]; then
  mkdir -p "${EKG_SHOTS_DIR:-$ROOT/ios/build/shots}"
  xcrun simctl spawn "$UDID" log show --style compact --last 1h --predicate 'process == "EKG" OR process == "linkd"' \
    >"${EKG_SHOTS_DIR:-$ROOT/ios/build/shots}/app-log-${EKG_LOOK:-light}.txt" 2>&1 || true
fi
exit $status
