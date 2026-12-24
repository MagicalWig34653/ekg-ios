#!/bin/bash
# Tests the iPhone's side of the transfer on the Mac against the real server of the Karoo (karoo/transfer).
# Usage: tools/transfer-test.sh [--filter testName …]; TRANSFER_BUILD: another folder for the build.
set -eu
cd "$(dirname "$0")/.."
[ -f karoo/settings.gradle.kts ] || { echo "Submodule missing: git submodule update --init" >&2; exit 1; }
. tools/java-home.sh
KAROO_CLASSPATH=$(karoo/gradlew -p . -q :transfer:demoClasspath | tail -1)
export KAROO_CLASSPATH
swift test --package-path ios/KarooTransfer --scratch-path "${TRANSFER_BUILD:-ios/build/transfer}" "$@"
