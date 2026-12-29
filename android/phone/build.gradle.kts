// The app on a phone, from the outside: phone-test.sh runs these on a simulated one.
plugins {
    alias(libs.plugins.android.test)
}

android {
    namespace = "live.bookworms.phone"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    targetProjectPath = ":app"
    // The tests run outside the app, so they can close it and open it again.
    experimentalProperties["android.experimental.self-instrumenting"] = true

    defaultConfig {
        minSdk = 29
        targetSdk = 36
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

kotlin {
    jvmToolchain(21)
    compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 }
}

dependencies {
    implementation(libs.junit)
    implementation(libs.test.runner)
    implementation(libs.test.junit)
    implementation(libs.uiautomator)
}
