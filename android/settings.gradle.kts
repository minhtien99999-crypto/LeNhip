// App Android của LeNhip (SRS V2.0 §03, LNH-D02). Lõi thuần Kotlin nằm ở build riêng `core/` để chạy fixture không cần Android SDK.
pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "LeNhip"
includeBuild("core")
include(":app")
