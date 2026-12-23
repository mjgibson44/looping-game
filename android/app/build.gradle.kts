import java.util.Properties

plugins {
    id("com.android.application")
    kotlin("android")
    kotlin("plugin.compose")
}

// Both apps carry the same version name: iOS's MARKETING_VERSION in project.yml.
val sharedVersionName = Regex("""MARKETING_VERSION:\s*"([^"]+)"""")
    .find(rootProject.file("../project.yml").readText())!!.groupValues[1]

// The upload key, from keystore.properties (never committed) or the environment (CI). See PLAY_STORE.md.
// Without one, a release build comes out unsigned.
val signing = Properties().apply {
    rootProject.file("keystore.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
}
fun signingValue(key: String, variable: String): String? =
    signing.getProperty(key) ?: System.getenv(variable)?.takeIf { it.isNotEmpty() }
val uploadKeystore = signingValue("storeFile", "ANDROID_KEYSTORE_FILE")

android {
    namespace = "com.mgibson.loopinggame"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.mgibson.loopinggame"
        minSdk = 26
        targetSdk = 36
        // Every upload to Google Play needs a higher one. A build can set it with -PversionCode=<n>.
        versionCode = (findProperty("versionCode") as String?)?.toInt() ?: 1
        versionName = sharedVersionName
    }

    signingConfigs {
        if (uploadKeystore != null) {
            create("upload") {
                storeFile = rootProject.file(uploadKeystore)
                storePassword = signingValue("storePassword", "ANDROID_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "ANDROID_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "ANDROID_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            // Installs beside the store version, so testing never touches its scores.
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("upload")
        }
        // For trying the game on a phone: the shrunk, full-speed release code, which needs no upload key
        // and installs beside the store version. (Debug builds of Compose run slowly.)
        create("preview") {
            initWith(getByName("release"))
            matchingFallbacks += "release"
            applicationIdSuffix = ".preview"
            versionNameSuffix = "-preview"
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    testOptions {
        unitTests {
            isIncludeAndroidResources = true
            all { test ->
                // A mirror to download Robolectric's Android from, if Maven Central refuses.
                (findProperty("robolectricRepo") as String?)?.let {
                    test.systemProperty("robolectric.dependency.repo.url", it)
                    test.systemProperty("robolectric.dependency.repo.id", "mirror")
                }
            }
        }
    }

    lint {
        abortOnError = true
        checkReleaseBuilds = false
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
    }

    // The shared Compose UI (also compiled by :desktop for checks and screenshots).
    sourceSets["main"].java.srcDirs("src/main/kotlin", "../ui/src")
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
}

dependencies {
    implementation(project(":core"))
    implementation(platform("androidx.compose:compose-bom:2025.06.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.core:core-ktx:1.16.0")

    // Starts the real app on the JVM (Robolectric), to catch a crash at launch without a phone.
    testImplementation(platform("androidx.compose:compose-bom:2025.06.01"))
    testImplementation("androidx.compose.ui:ui-test-junit4")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.robolectric:robolectric:4.16")
}
