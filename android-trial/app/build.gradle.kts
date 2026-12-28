plugins { id("com.android.application"); id("org.jetbrains.kotlin.android") }
android {
    namespace = "live.bookworms.trial"
    compileSdk = 36
    defaultConfig { applicationId = "live.bookworms.trial"; minSdk = 29; targetSdk = 36; versionCode = 1; versionName = "trial" }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    buildTypes { release { isMinifyEnabled = false; signingConfig = signingConfigs.getByName("debug") } }
    testOptions { unitTests.isIncludeAndroidResources = true; unitTests.all { it.systemProperty("robolectric.dependency.repo.url", "https://maven-central.storage-download.googleapis.com/maven2"); it.systemProperty("robolectric.dependency.repo.id", "mirror"); it.systemProperty("robolectric.graphicsMode", "NATIVE"); it.maxHeapSize = "3g"; it.testLogging.showStandardStreams = true } }
}
kotlin { jvmToolchain(21); compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }
dependencies { testImplementation("junit:junit:4.13.2"); testImplementation("org.robolectric:robolectric:4.18.1") }
