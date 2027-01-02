import java.security.MessageDigest
import java.util.Base64
import javax.inject.Inject
import org.gradle.api.artifacts.component.ModuleComponentIdentifier
import org.gradle.api.artifacts.result.ResolvedComponentResult
import org.gradle.api.artifacts.result.ResolvedDependencyResult

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.roborazzi)
}

/** From the environment or a Gradle property, never from a file here: the repository is public. */
fun setting(name: String, otherwise: String = ""): String =
    providers.environmentVariable(name).orElse(providers.gradleProperty(name)).getOrElse(otherwise)

val cases = rootProject.layout.projectDirectory.dir("../shared/cases")

android {
    namespace = "live.bookworms.app"
    // Compose 1.13 needs 37.1.
    compileSdk { version = release(37) { minorApiLevel = 1 } }

    defaultConfig {
        applicationId = "live.bookworms.app"
        minSdk = 29
        targetSdk = 36
        versionCode = 1
        versionName = "0.1"
        buildConfigField("String", "SUPABASE_URL", "\"${setting("AURORA_SUPABASE_URL")}\"")
        buildConfigField("String", "SUPABASE_KEY", "\"${setting("AURORA_SUPABASE_KEY")}\"")
        // When its code was taken from main, in seconds, for a build that goes to a store. No other build has it.
        buildConfigField("String", "SOURCE_DATE", "\"${setting("AURORA_SOURCE_DATE")}\"")
        // "test" for a copy that sends usage stats and crash reports, marked as a test. Others from a computer send none.
        buildConfigField("String", "REPORTS", "\"${setting("AURORA_REPORTS")}\"")
        // Which Firebase project carries the alerts. A copy without them has no push, and no button for it.
        for (part in listOf("PROJECT", "APP", "KEY", "SENDER")) buildConfigField("String", "FIREBASE_$part", "\"${setting("AURORA_FIREBASE_$part")}\"")
        // Only the phone tests ask another one: a copy on the computer (android/phone-test.sh).
        buildConfigField("String", "WEBSITE", "\"${setting("AURORA_WEBSITE", "https://bookworms.live")}\"")
    }

    buildFeatures { buildConfig = true }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions.unitTests {
        isIncludeAndroidResources = true
        all {
            // Changed or missing pictures, or another place for them, run the tests again.
            it.inputs.files(layout.projectDirectory.dir("src/test/pictures").asFileTree).withPathSensitivity(PathSensitivity.RELATIVE)
            it.inputs.property("picturesTo", providers.environmentVariable("PICTURES_TO").orElse(""))
            it.systemProperty("robolectric.dependency.repo.url", "https://maven-central.storage-download.googleapis.com/maven2")
            it.systemProperty("robolectric.dependency.repo.id", "central")
            it.systemProperty("robolectric.graphicsMode", "NATIVE")
            // Answers the website's own code gave, for screens that only draw them.
            it.inputs.dir(cases).withPathSensitivity(PathSensitivity.RELATIVE)
            it.systemProperty("shared.cases", cases.asFile.absolutePath)
            it.maxHeapSize = "3g"
            it.maxParallelForks = Runtime.getRuntime().availableProcessors().coerceIn(2, 4)
        }
    }
}

kotlin {
    jvmToolchain(21)
    compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 }
}

dependencies {
    implementation(project(":rules"))
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.material3)
    implementation(libs.activity.compose)
    implementation(libs.lifecycle.viewmodel.compose)
    implementation(libs.lifecycle.runtime.compose)
    implementation(libs.lifecycle.viewmodel.navigation3)
    implementation(libs.navigation3.ui)
    implementation(libs.browser)
    implementation(libs.coroutines.android)
    implementation(libs.coroutines.play.services)
    implementation(libs.firebase.messaging)
    implementation(libs.serialization.json)
    implementation(libs.supabase.auth)
    implementation(libs.supabase.postgrest)
    implementation(libs.supabase.storage)
    implementation(libs.supabase.realtime)
    implementation(libs.ktor.okhttp)
    implementation(libs.coil.compose)
    implementation(libs.coil.okhttp)
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(libs.coroutines.test)
    testImplementation(libs.ktor.mock)
    testImplementation(libs.coil.test)
    testImplementation(platform(libs.compose.bom))
    testImplementation(libs.compose.ui.test)
    debugImplementation(libs.compose.ui.test.manifest)
    testImplementation(libs.roborazzi)
    testImplementation(libs.roborazzi.compose)
}

// The website's picture reader (tesseract.js, src/lib/ocr.ts), for assets/reader: its page, one
// engine and what it knows of English. What comes has to be what it was when it was added.
val readerPackages = configurations.create("readerPackages")

abstract class ReaderFiles : DefaultTask() {
    @get:InputFiles @get:PathSensitive(PathSensitivity.NAME_ONLY) abstract val packages: ConfigurableFileCollection
    @get:Input abstract val sums: SetProperty<String>
    @get:Input abstract val wanted: SetProperty<String>
    @get:OutputDirectory abstract val into: DirectoryProperty
    @get:Inject abstract val archives: ArchiveOperations

    @TaskAction fun unpack() {
        val to = into.get().dir("reader").asFile
        to.deleteRecursively()
        to.mkdirs()
        for (pack in packages) {
            val sum = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-512").digest(pack.readBytes()))
            check(sum in sums.get()) { "${pack.name} isn't what it was: sha512-$sum" }
            archives.tarTree(archives.gzip(pack)).matching { include(wanted.get()) }.files.forEach { file ->
                // Unzipped here, because Android takes the .gz off what it packs.
                val from = if (file.extension == "gz") archives.gzip(file).read() else file.inputStream()
                from.use { to.resolve(file.name.removeSuffix(".gz")).outputStream().use(it::copyTo) }
            }
        }
        check(to.list().size == wanted.get().size) { "Only ${to.list().toList()} was found." }
    }
}

val readerFiles = tasks.register<ReaderFiles>("readerFiles") {
    packages.from(readerPackages)
    sums = setOf(
        "exPBkd+z+wM1BuMkx/Bjv43OeLBxhL5kKWsz/9JY+DXcXdiBjiAch0V49QR3oAJqCaL5qURE0vx9Eo+G5YE7mA==",
        "WnNH518NzmbSq9zgTPeoF8c+xmilS8rFIl1YKbk/ptuuc7p6cLNELNuPAzcmsYw450ca6bLa8j3t0VAtq435Vw==",
        "mbTumm6KQPUHyzTPQaF3ObXYnx0SqqfV2nabqFVQBwD6Kl7PhGSLSzOlfFTWy0P3BjghaSKA2W9GB19Jk+ZcTg==",
    )
    wanted = setOf(
        "package/dist/tesseract.min.js", "package/dist/worker.min.js",
        "package/tesseract-core-simd-lstm.js", "package/tesseract-core-simd-lstm.wasm",
        "package/4.0.0_best_int/eng.traineddata.gz",
    )
}
androidComponents.onVariants { it.sources.assets?.addGeneratedSourceDirectory(readerFiles, ReaderFiles::into) }

dependencies {
    readerPackages("npm:tesseract.js:7.0.0@tgz")
    readerPackages("npm:tesseract.js-core:7.0.0@tgz")
    readerPackages("npm.tesseract.js-data:eng:1.0.0@tgz")
}

// What's in the release build, for the test that each of them has its notice in the app
// (AcknowledgementsTest): "group:name", of ours and of what those bring along.
val libraries = objects.setProperty<String>()

fun namesIn(files: Configuration) = files.incoming.resolutionResult.rootComponent.map { root ->
    val seen = linkedSetOf<ResolvedComponentResult>()
    fun follow(one: ResolvedComponentResult) {
        if (seen.add(one)) one.dependencies.filterIsInstance<ResolvedDependencyResult>().forEach { follow(it.selected) }
    }
    follow(root)
    seen.mapNotNull { (it.id as? ModuleComponentIdentifier)?.run { "$group:$module" } }.sorted()
}

libraries.addAll(namesIn(readerPackages))
androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { libraries.addAll(namesIn(it.runtimeConfiguration)) }

class Named(@get:Input val names: Provider<Set<String>>) : CommandLineArgumentProvider {
    override fun asArguments() = listOf("-Dlibraries=${names.get().joinToString(",")}")
}
tasks.withType<Test>().configureEach { jvmArgumentProviders += Named(libraries) }
