#!/bin/bash
# Signed release archive of the iPhone app and, on request, the upload to TestFlight (internal testing only).
# Uses the Apple account that is signed in to Xcode; the first run registers the bundle ID de.linolaske.ekg.
# Usage: sparsam tools/testflight.sh archive <build number>
#        tools/testflight.sh upload     (last archive; refused without a release for exactly this archive, see upload-tor.py)
# EKG_OUT_DIR: output folder (default ios/build/testflight), EKG_DERIVED_DATA: Xcode's build folder.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${EKG_OUT_DIR:-$PWD/ios/build/testflight}"
ARCHIVE="$OUT/EKG.xcarchive"
mkdir -p "$OUT"

case "${1:-}" in
archive)
  build="${2:-}"
  [[ "$build" =~ ^[1-9][0-9]*$ ]] || { echo "Usage: $0 archive <build number>" >&2; exit 2; }
  [ -f karoo/settings.gradle.kts ] || { echo "Submodule missing: git submodule update --init" >&2; exit 1; }
  (cd ios && xcodegen generate -q)
  rm -rf "$ARCHIVE"
  xcodebuild archive -project ios/EKG.xcodeproj -scheme EKG -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
    -derivedDataPath "${EKG_DERIVED_DATA:-$OUT/dd}" -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$build"
  echo "Archive: $ARCHIVE (build $build)"
  ;;
upload)
  build=$(/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleVersion" "$ARCHIVE/Info.plist")
  "$HOME/Development/orchestrator/tools/testflight-upload.sh" ekg-ios "$build" "$ARCHIVE" -- xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist ios/ExportOptions.plist \
    -exportPath "$OUT/export" -allowProvisioningUpdates
  ;;
*)
  echo "Usage: $0 archive <build number> | upload" >&2; exit 2 ;;
esac
