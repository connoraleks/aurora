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
    }
}

rootProject.name = "BookWorms"
include(":rules", ":app", ":phone")
