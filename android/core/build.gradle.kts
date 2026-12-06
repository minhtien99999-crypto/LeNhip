plugins {
    kotlin("jvm") version "2.0.21"
}

group = "vn.ledb.lenhip"
version = "0.1.0"

repositories { mavenCentral() }

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

kotlin { compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) } }

dependencies {
    testImplementation(kotlin("test"))
}

tasks.test {
    useJUnitPlatform()
    // Fixture dùng chung với web và iOS: contracts/ ở gốc repo, không chép sang đây.
    systemProperty("lenhip.contracts", rootDir.resolve("../../contracts").canonicalPath)
    testLogging { events("passed", "failed"); showStandardStreams = false }
}
