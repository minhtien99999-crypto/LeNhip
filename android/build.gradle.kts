// Phiên bản được ghim theo SRS V1.1 §04 («pin phiên bản compiler, SDK và dependencies»). Chưa dựng thử trên máy có Android SDK:
// xem android/README.md.
plugins {
    id("com.android.application") version "8.13.0" apply false
    id("org.jetbrains.kotlin.android") version "2.0.21" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.21" apply false
}
