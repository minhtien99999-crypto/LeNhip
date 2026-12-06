import Foundation
import LeNhipCore

/// Dữ liệu riêng của app trên máy: lựa chọn bật từng mục, nguồn ngủ đã xác nhận, analysis_zone, số revision và dấu vân tay (băm).
/// Không có số liệu sức khỏe. Không đồng bộ iCloud (UserDefaults chuẩn, không dùng NSUbiquitousKeyValueStore).
final class LocalPrefs: @unchecked Sendable {
    private let d = UserDefaults.standard

    var sleepEnabled: Bool { get { d.bool(forKey: "sleep_enabled") } set { d.set(newValue, forKey: "sleep_enabled") } }
    var stepsEnabled: Bool { get { d.bool(forKey: "steps_enabled") } set { d.set(newValue, forKey: "steps_enabled") } }
    var selectedSource: String? { get { d.string(forKey: "selected_source") } set { d.set(newValue, forKey: "selected_source") } }
    var revision: Int64 { get { Int64(d.integer(forKey: "source_revision")) } set { d.set(Int(newValue), forKey: "source_revision") } }
    var fingerprint: String? { get { d.string(forKey: "fingerprint") } set { d.set(newValue, forKey: "fingerprint") } }

    /// analysis_zone cố định từ lần mở đầu (SRS V1.1 §07); đổi zone là thao tác riêng, tính lại cả chuỗi.
    var analysisZone: String {
        if let z = d.string(forKey: "analysis_zone"), Zone.isValidZone(z) { return z }
        let z = TimeZone.current.identifier
        d.set(z, forKey: "analysis_zone")
        return z
    }

    func export() -> Json {
        .object([
            ("scope", .of("app_local_only")), ("sleep_enabled", .of(sleepEnabled)), ("steps_enabled", .of(stepsEnabled)),
            ("selected_source", .of(selectedSource)), ("analysis_zone", .of(analysisZone)), ("source_revision", .of(revision)),
        ])
    }

    func erase() {
        for k in ["sleep_enabled", "steps_enabled", "selected_source", "source_revision", "fingerprint", "analysis_zone"] { d.removeObject(forKey: k) }
    }
}
