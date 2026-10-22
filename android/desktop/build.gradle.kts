plugins {
    kotlin("jvm")
    kotlin("plugin.compose")
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin {
    compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
    // The shared UI, compiled here against Compose for Desktop and in :app against Jetpack Compose.
    sourceSets["main"].kotlin.srcDir("../ui/src")
}

// Compose for Desktop 1.5 is the last release that resolves from Maven Central alone (later ones pull
// androidx artifacts from Google's Maven). The shared UI only uses API that Jetpack Compose has too.
val composeVersion = "1.5.12"

dependencies {
    implementation(project(":core"))
    implementation("org.jetbrains.compose.ui:ui-desktop:$composeVersion")
    implementation("org.jetbrains.compose.foundation:foundation-desktop:$composeVersion")
    implementation("org.jetbrains.compose.material3:material3-desktop:$composeVersion")
    implementation("org.jetbrains.compose.material:material-icons-extended-desktop:$composeVersion")
    implementation("org.jetbrains.skiko:skiko-awt-runtime-linux-x64:0.7.85.4")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-swing:1.8.0")
}

tasks.register<JavaExec>("run") {
    group = "application"
    mainClass.set("com.mgibson.loopinggame.desktop.MainKt")
    classpath = sourceSets["main"].runtimeClasspath
    workingDir = rootProject.projectDir
    // Splits on spaces, keeping "quoted words" together (for -rules "Lives Expert").
    val raw = project.findProperty("appArgs") as String? ?: ""
    args = Regex("\"([^\"]*)\"|'([^']*)'|(\\S+)").findAll(raw)
        .map { m -> m.groupValues.drop(1).first { it.isNotEmpty() } }.toList()
}

