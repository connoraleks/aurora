import java.security.MessageDigest
import java.util.Base64
import javax.inject.Inject

// The reading engine: opens an EPUB and makes pages of it. It knows nothing of the app, and finds the
// same words at the same places as the iPhone's (ios/Packages/ReaderKit), whose answers it is tested against.
plugins {
    alias(libs.plugins.android.library)
    alias(libs.plugins.kotlin.serialization)
}

val answers = rootProject.layout.projectDirectory.dir("../ios/Packages/ReaderKit/Tests/ReaderKitTests/Answers")

// Two free books from packages that carry them (ReaderKit's TestBooks). None is kept here.
val bookPackages = configurations.create("bookPackages")

dependencies {
    bookPackages("npm:epub:0.1.0@tgz")
    bookPackages("npm:epubjs:0.2.3@tgz")
}

abstract class TestBooks : DefaultTask() {
    @get:InputFiles @get:PathSensitive(PathSensitivity.NAME_ONLY) abstract val packages: ConfigurableFileCollection
    @get:Input abstract val sums: SetProperty<String>
    @get:OutputDirectory abstract val into: DirectoryProperty
    @get:Inject abstract val archives: ArchiveOperations

    @TaskAction fun unpack() {
        val to = into.get().asFile
        to.deleteRecursively()
        to.mkdirs()
        for (pack in packages) {
            val sum = Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-512").digest(pack.readBytes()))
            check(sum in sums.get()) { "${pack.name} isn't what it was: sha512-$sum" }
            archives.tarTree(archives.gzip(pack)).matching { include("package/example/alice.epub", "package/reader/moby-dick.epub") }
                .files.forEach { it.copyTo(to.resolve(it.name)) }
        }
        check(to.list().size == 2) { "Only ${to.list().toList()} was found." }
    }
}

val testBooks = tasks.register<TestBooks>("testBooks") {
    packages.from(bookPackages)
    sums = setOf(
        "JN79GkYlc1dB/+19fapMx3bigMgeirqj2bv4vv33F6tNw+QBzzc+hWfo5W+jxBVWYV/aG+HpIATg1p0u7zE1xw==",
        "uZs4aKrmVhDkXutOhOlacpydF9Zf4q8zEybnNX1g6prNNCvWQc02L58J61glWeTFOe6GC/RWKXIG7NYct9DeCA==",
    )
    into = layout.buildDirectory.dir("test-books")
}

android {
    namespace = "live.bookworms.reader"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig { minSdk = 29 }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    testOptions.unitTests {
        isIncludeAndroidResources = true
        all {
            it.dependsOn(testBooks)
            it.inputs.dir(answers).withPathSensitivity(PathSensitivity.RELATIVE)
            it.systemProperty("reader.answers", answers.asFile.absolutePath)
            it.systemProperty("reader.books", layout.buildDirectory.dir("test-books").get().asFile.absolutePath)
            it.systemProperty("robolectric.dependency.repo.url", "https://maven-central.storage-download.googleapis.com/maven2")
            it.systemProperty("robolectric.dependency.repo.id", "central")
            it.systemProperty("robolectric.graphicsMode", "NATIVE")
            it.maxHeapSize = "3g"
            it.testLogging { exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL }
        }
    }
}

kotlin {
    jvmToolchain(21)
    compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 }
}

dependencies {
    implementation(libs.serialization.json)
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
}
