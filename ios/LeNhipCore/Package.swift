// swift-tools-version:6.0
// Lõi dùng chung của app iOS: LNH-SLEEP-1, JCS, Bản tóm tắt buổi sáng, hợp đồng HealthSource. Thuần Swift + Foundation, không
// HealthKit hay SwiftUI, để chạy fixture trên macOS lẫn Linux: `swift test` trong thư mục này.
import PackageDescription

let package = Package(
    name: "LeNhipCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "LeNhipCore", targets: ["LeNhipCore"])],
    targets: [
        .target(name: "LeNhipCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "LeNhipCoreTests", dependencies: ["LeNhipCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
