import SwiftUI

@main
struct LeNhipApp: App {
    @State private var store = BriefStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            MorningBriefView(store: store)
                .preferredColorScheme(.dark)
                // Quyền có thể đổi trong ứng dụng Sức khỏe khi app ở nền: đọc lại mỗi lần quay về.
                .onChange(of: phase) { _, p in if p == .active { Task { await store.reload() } } }
                .task { await store.reload() }
        }
    }
}
