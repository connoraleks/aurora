// Maven Central comes from Google's copy of it: the address itself often answers 429 to the cloud.
pluginManagement {
    repositories {
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        google()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        google()
        // The website's own picture reader (app/build.gradle.kts), from where the website has it.
        for ((group, path) in listOf("npm" to "[module]", "npm.tesseract.js-data" to "@tesseract.js-data/[module]")) {
            exclusiveContent {
                forRepository {
                    ivy("https://registry.npmjs.org") {
                        name = group
                        patternLayout { artifact("$path/-/[module]-[revision].[ext]") }
                        metadataSources { artifact() }
                    }
                }
                filter { includeGroup(group) }
            }
        }
    }
}

rootProject.name = "BookWorms"
include(":rules", ":reader", ":app", ":phone")
