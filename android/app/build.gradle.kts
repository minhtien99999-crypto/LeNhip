plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "vn.ledb.lenhip"
    compileSdk = 36

    defaultConfig {
        // Giả định: mã ứng dụng tạm. Đổi trước khi đăng ký Play Console.
        applicationId = "vn.ledb.lenhip"
        // SRS V1.1 §04, V2.0 §03: Android 14 trở lên, có Health Connect.
        minSdk = 34
        targetSdk = 36
        versionCode = 1
        versionName = "0.1.0-beta"
        // Beta chỉ tiếng Việt (SRS V2.0 §01); tài nguyên mặc định viết tiếng Việt.
        resourceConfigurations += listOf("vi")
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true }
}

dependencies {
    implementation("vn.ledb.lenhip:core")

    implementation("androidx.health.connect:connect-client:1.1.0")

    val composeBom = platform("androidx.compose:compose-bom:2025.08.00")
    implementation(composeBom)
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.9.2")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.9.2")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
}
