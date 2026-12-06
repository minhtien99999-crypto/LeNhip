import Foundation

// Phần sức khỏe của Bản tóm tắt buổi sáng (SRS V2.0 §01 G1‑H, §03), thuần, cùng hành vi với Brief.kt của Android.
// Tương ứng web/shared/brief-health.js, nhưng tách riêng giấc ngủ và bước chân vì §03 yêu cầu xin quyền từng mục khi người dùng
// bật mục đó. Mỗi dòng phân biệt: có dữ liệu, thiếu dữ liệu, nguồn không sẵn sàng, quyền bị thu hồi, và chưa bật.
// HealthKit không cho biết người dùng từ chối quyền đọc hay chưa có số liệu: dòng khi đó hiện «thiếu dữ liệu» trung tính.

/// Kết quả availability() của HealthSource (SRS V1.1 §06).
public enum Availability: String, Sendable { case AVAILABLE, OS_UNSUPPORTED, PROFILE_UNSUPPORTED, UPDATE_REQUIRED, UNKNOWN }

/// Loại dữ liệu xin đọc. Beta chỉ có hai loại này.
public enum HealthType: String, CaseIterable, Sendable { case STEPS, SLEEP }

/// Lựa chọn của người dùng trong app cộng quyền của hệ điều hành cho một mục.
/// NOT_ENABLED: chưa bật trong LeNhip. ENABLED: đã bật (iOS không cho biết quyền đọc đã cấp hay chưa).
/// REVOKED: đã bật rồi tắt lại trong LeNhip, hoặc hệ điều hành báo quyền bị thu hồi.
public enum Access: String, Sendable { case NOT_ENABLED, ENABLED, REVOKED }

public enum LineState: String, Sendable { case DATA, MISSING, UNAVAILABLE, REVOKED, OFF }

public struct BriefLine: Equatable, Sendable {
    public let state: LineState
    public let value: Int64?
}

public struct MorningBriefHealth: Equatable, Sendable {
    /// Giấc ngủ đêm qua = episode chính kết thúc trong ngày hôm nay (local), đơn vị giây.
    public let sleep: BriefLine
    /// Bước chân của hôm qua (ngày đã kết thúc gần nhất).
    public let steps: BriefLine
    /// Ngày hôm nay theo analysis_zone.
    public let today: String?
    /// Nguồn ngủ tự chọn, cần người dùng xác nhận (LNH-SLEEP-1 bước 1).
    public let sourceNeedsConfirmation: Bool
}

public enum Brief {
    public static func health(availability: Availability, sleepAccess: Access, stepsAccess: Access, days: HealthDays?) -> MorningBriefHealth {
        let list = days?.days ?? []
        let today = list.last
        let yesterday = list.count >= 2 ? list[list.count - 2] : nil
        func line(_ access: Access, _ value: Int64?) -> BriefLine {
            if access == .NOT_ENABLED { return BriefLine(state: .OFF, value: nil) }
            if access == .REVOKED { return BriefLine(state: .REVOKED, value: nil) }
            if availability != .AVAILABLE || days == nil || list.count < 2 { return BriefLine(state: .UNAVAILABLE, value: nil) }
            guard let value else { return BriefLine(state: .MISSING, value: nil) }
            return BriefLine(state: .DATA, value: value)
        }
        return MorningBriefHealth(
            sleep: line(sleepAccess, today?.sleepSeconds),
            steps: line(stepsAccess, yesterday?.steps),
            today: days?.summary.today,
            sourceNeedsConfirmation: sleepAccess == .ENABLED && days?.source.selection == .MOST_RECENT_NEEDS_CONFIRMATION)
    }

    /// Giờ và phút của một thời lượng, làm tròn xuống phút như formatDuration() của web.
    public static func hoursMinutes(_ seconds: Int64) -> (hours: Int64, minutes: Int64) {
        let m = seconds / 60
        return (m / 60, m % 60)
    }
}
