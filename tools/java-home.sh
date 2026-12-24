# Sourced: picks a JDK 25 for Gradle. An existing JAVA_HOME wins (CI), then one that Gradle has downloaded, then the system's.
if [ ! -d "${JAVA_HOME:-}" ]; then
  JAVA_HOME="$(find "$HOME/.gradle/jdks" -maxdepth 5 -type d -path '*/jdk-25*/Contents/Home' 2>/dev/null | sort | tail -1)"
  [ -n "$JAVA_HOME" ] || JAVA_HOME="$(/usr/libexec/java_home -v 25 2>/dev/null || true)"
  export JAVA_HOME
fi
[ -d "$JAVA_HOME" ] || { echo "No JDK 25 found: set JAVA_HOME" >&2; exit 1; }
