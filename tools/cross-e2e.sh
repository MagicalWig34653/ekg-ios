#!/bin/bash
# Both real apps together: the Karoo app in the emulator shows the QR code, the iPhone app in a simulator reads it, afterwards
# a new recording comes by itself. Needs a checkout of ekg-karoo with built debug APKs and its emulator (tools/avd.sh there).
# Usage: tools/cross-e2e.sh <ekg-karoo>; EKG_LOOK, EKG_SHOTS_DIR, EKG_DERIVED_DATA as in tools/ios-e2e.sh
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOOK="${EKG_LOOK:-light}"
SHOTS="${EKG_SHOTS_DIR:-$ROOT/ios/build/shots}"
DD="${EKG_DERIVED_DATA:-$ROOT/ios/build/dd}"

if [ -z "${UDID:-}" ]; then # first round: build, start the simulator, then the emulator calls this script again
  . "$ROOT/tools/java-home.sh"
  (cd "$ROOT/ios" && xcodegen generate -q)
  xcodebuild build-for-testing -project "$ROOT/ios/EKG.xcodeproj" -scheme EKG -destination "generic/platform=iOS Simulator" \
    -derivedDataPath "$DD" ARCHS="$(uname -m)" -quiet
  UDID=$(xcrun simctl create "EKG cross $$" "iPhone 17e")
  trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true; xcrun simctl delete "$UDID"' EXIT
  xcrun simctl bootstatus "$UDID" -b >/dev/null
  export UDID
  cd "$1"
  SKIP_BUILD=1 THEN="bash $ROOT/tools/cross-e2e.sh" tools/e2e.sh none
  exit
fi

WORK=$(mktemp -d)
trap 'rm -r "$WORK"' EXIT
cat > "$WORK/qr.swift" <<'S'
import CoreImage
let image = CIImage(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))!
let found = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)!.features(in: image)
print((found.first as! CIQRCodeFeature).messageString!)
S
swiftc -o "$WORK/qr" "$WORK/qr.swift"
APKS=app/build/outputs/apk
$ADB install -r -g $APKS/debug/app-debug.apk >/dev/null
$ADB install -r -g $APKS/androidTest/debug/app-debug-androidTest.apk >/dev/null
$ADB shell cmd uimode night "$([ "$LOOK" = dark ] && echo yes || echo no)" >/dev/null
$ADB shell am instrument -w -e theme "$LOOK" -e cross true -e class de.ekgkaroo.CrossDeviceTest \
  de.ekgkaroo.test/androidx.test.runner.AndroidJUnitRunner > "$WORK/karoo.log" 2>&1 &
KAROO=$!
ON_KAROO=/sdcard/Android/data/de.ekgkaroo/files/shots
for _ in $(seq 60); do
  $ADB pull "$ON_KAROO/cross-code-$LOOK.png" "$WORK/code.png" >/dev/null 2>&1 && break
  sleep 1
done
CODE=$("$WORK/qr" "$WORK/code.png")
# the port of the server is in the code, after "EKG1:", kind and address
PORT=$(python3 -I -c 'import base64,sys; b=base64.urlsafe_b64decode(sys.argv[1][5:]+"=="); print(int.from_bytes(b[5:7],"big"))' "$CODE")
$ADB forward "tcp:$PORT" "tcp:$PORT" >/dev/null
status=0
TEST_RUNNER_KAROO_CODE="$CODE" TEST_RUNNER_LOOK="$LOOK" TEST_RUNNER_SHOTS_DIR="$SHOTS" xcodebuild test-without-building \
  -project "$ROOT/ios/EKG.xcodeproj" -scheme EKG -destination "id=$UDID" -derivedDataPath "$DD" \
  -collect-test-diagnostics never -parallel-testing-enabled NO -only-testing:EKGUITests/CrossDeviceTests || status=1
wait $KAROO || status=1
cat "$WORK/karoo.log"
grep -q '^OK (' "$WORK/karoo.log" || status=1
mkdir -p "$SHOTS/$LOOK"
$ADB pull "$ON_KAROO/." "$SHOTS/$LOOK/" >/dev/null
exit $status
