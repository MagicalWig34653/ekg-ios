# Sourced from the repository root: picks the JDK for Gradle.
# An existing JAVA_HOME wins (CI), otherwise a JDK 25 that Gradle has downloaded, or one from macOS (25 or newer).
if [ ! -d "${JAVA_HOME:-}" ]; then
  JAVA_HOME="$(ls -d "$HOME"/.gradle/jdks/*/jdk-25*/Contents/Home 2>/dev/null | tail -1 || true)"
  [ -d "$JAVA_HOME" ] || JAVA_HOME="$(/usr/libexec/java_home -v 25 2>/dev/null || true)"
  export JAVA_HOME
fi
[ -d "$JAVA_HOME" ] || { echo "No JDK found: set JAVA_HOME" >&2; exit 1; }
