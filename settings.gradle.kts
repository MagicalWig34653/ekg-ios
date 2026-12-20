// The shared core (file format, recording logic, test data) lives only in ekg-karoo, included as submodule karoo/.
pluginManagement {
    repositories {
        gradlePluginPortal()
        mavenCentral()
    }
}
dependencyResolutionManagement {
    repositories { mavenCentral() }
}
rootProject.name = "ekg-ios"
include(":core")
project(":core").projectDir = file("karoo/core")
