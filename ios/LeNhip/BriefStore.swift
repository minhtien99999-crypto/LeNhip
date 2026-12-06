import Foundation
import LeNhipCore
import Observation

/// Dựng Bản tóm tắt buổi sáng hoàn toàn trên thiết bị (SRS V2.0 §03, X11): không gọi mạng, không gọi LeLe.
/// Số liệu chỉ ở trong bộ nhớ của tiến trình.
@MainActor
@Observable
final class BriefStore {
    private(set) var loading = true
    private(set) var availability: Availability = .UNKNOWN
    private(set) var zone = ""
    private(set) var health: MorningBriefHealth?
    private(set) var sourceId: String?

    let prefs = LocalPrefs()
    private let source: HealthKitSource

    init() { source = HealthKitSource(prefs: prefs) }

    /// iOS không cho biết quyền đọc đã cấp hay chưa: mục đã bật luôn là ENABLED, thiếu số liệu hiện trung tính.
    private func access(_ t: HealthType) -> Access {
        (t == .SLEEP ? prefs.sleepEnabled : prefs.stepsEnabled) ? .ENABLED : .NOT_ENABLED
    }

    func reload() async {
        loading = true
        let zone = prefs.analysisZone
        let availability = await source.availability()
        var days: HealthDays?
        let types = Set(HealthType.allCases.filter { access($0) == .ENABLED })
        if availability == .AVAILABLE, !types.isEmpty {
            let now = Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
            days = try? Sleep.computeHealthDays(try await source.readWindow(analysisZone: zone, nowMs: now, types: types))
        }
        self.zone = zone
        self.availability = availability
        self.health = Brief.health(availability: availability, sleepAccess: access(.SLEEP), stepsAccess: access(.STEPS), days: days)
        self.sourceId = days?.source.id
        loading = false
    }

    /// Người dùng bật một mục: ghi lựa chọn, xin đúng một loại quyền ở foreground, rồi đọc lại.
    func enable(_ t: HealthType) async {
        if t == .SLEEP { prefs.sleepEnabled = true } else { prefs.stepsEnabled = true }
        _ = await source.requestReadAccess([t])
        await reload()
    }

    /// Tắt trong LeNhip: ngừng đọc mục đó. Quyền của iOS vẫn do người dùng quản lý trong ứng dụng Sức khỏe.
    func disable(_ t: HealthType) async {
        if t == .SLEEP { prefs.sleepEnabled = false } else { prefs.stepsEnabled = false }
        await reload()
    }

    func confirmSource(_ id: String) async {
        prefs.selectedSource = id
        await reload()
    }
}
