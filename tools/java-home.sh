# Sourced from the repository root: picks the JDK for Gradle.
# An existing JAVA_HOME wins (CI), otherwise the JDK that ekg-karoo pins for this Mac.
if [ ! -d "${JAVA_HOME:-}" ]; then
  JAVA_HOME="$(sed -n 's/^org.gradle.java.home=//p' karoo/gradle.properties)"
  export JAVA_HOME
fi
# Gradle must not pick up the pinned path on machines that do not have it
[ -d "$JAVA_HOME" ] || { echo "No JDK found: set JAVA_HOME" >&2; exit 1; }
