pluginManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        mavenCentral()
        gradlePluginPortal()
    }
    plugins {
        kotlin("jvm") version "2.0.21"
        kotlin("android") version "2.0.21"
        kotlin("plugin.compose") version "2.0.21"
        kotlin("plugin.serialization") version "2.0.21"
        id("com.android.application") version "8.13.2"
    }
}

dependencyResolutionManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        mavenCentral()
    }
}

rootProject.name = "TwoThumbsUp"

// Game logic, generators and models: plain Kotlin, unit tested on the JVM.
include(":core")
// A desktop build of the same Compose UI (`ui/src`), for quick checks and screenshots without a device.
include(":desktop")

// The Android app needs the Android SDK. It's left out when there isn't one (set ANDROID_HOME, or
// sdk.dir in local.properties, which Android Studio writes for you).
val localProperties = file("local.properties").takeIf { it.exists() }?.readText().orEmpty()
val hasAndroidSdk = System.getenv("ANDROID_HOME") != null || System.getenv("ANDROID_SDK_ROOT") != null ||
    localProperties.lines().any { it.trim().startsWith("sdk.dir") }
if (hasAndroidSdk) include(":app")
