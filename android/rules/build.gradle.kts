// Every rule Android shares with the website and the iPhone app. Plain Kotlin on purpose: an
// Android import can't compile here, so each rule can be checked in a second, without a phone.
plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

kotlin {
    jvmToolchain(21)
    compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 }
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    implementation(libs.serialization.json)
    testImplementation(libs.junit)
}

val cases = rootProject.layout.projectDirectory.dir("../shared/cases")

tasks.test {
    // Changed answers run the tests again.
    inputs.dir(cases).withPathSensitivity(PathSensitivity.RELATIVE)
    systemProperty("shared.cases", cases.asFile.absolutePath)
    // The iPhone app's words, which IPhoneWordsTest reads.
    inputs.files(listOf("Auth/SignInErrors", "Auth/WelcomeView", "Shelf/LogProgressSheet").map { rootProject.layout.projectDirectory.file("../ios/Aurora/$it.swift") })
    // Which answers differ, in the check's own log.
    testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
}
