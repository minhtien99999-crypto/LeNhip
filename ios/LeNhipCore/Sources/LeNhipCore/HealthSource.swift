import Foundation

/// Hợp đồng HealthSource v1 (SRS V1.1 §06, V2.0 §03), phần không phụ thuộc hệ điều hành. Adapter HealthKit nằm ở target app.
///
/// - availability(): AVAILABLE, OS_UNSUPPORTED, PROFILE_UNSUPPORTED, UPDATE_REQUIRED hoặc UNKNOWN.
/// - requestReadAccess(types): foreground, từng loại riêng. Kết quả chỉ nói yêu cầu đã hoàn tất, không suy ra đã được cấp.
/// - readWindow(): đọc thô cửa sổ 8 ngày local (7 ngày đã kết thúc và hôm nay) sang SleepInput; phép tính dùng chung
///   Sleep.computeHealthDays. Dữ liệu không rời thiết bị, không gửi máy chủ.
/// - exportLocalData() / eraseCache(): chỉ dữ liệu riêng của app (lựa chọn, dấu vân tay revision), không phải dữ liệu của OS.
public protocol HealthSource: Sendable {
    func availability() async -> Availability
    func requestReadAccess(_ types: Set<HealthType>) async -> Bool
    func readWindow(analysisZone: String, nowMs: Int64, types: Set<HealthType>) async throws -> SleepInput
    func exportLocalData() -> Json
    func eraseCache()
}

/// Tính source_revision từ dấu vân tay của bản ghi đã đọc: thêm, sửa, xóa bản ghi hay đổi nguồn chọn thì revision tăng một.
/// Chỉ giữ số revision và một chuỗi băm, không giữ số liệu.
public struct RevisionCounter: Sendable {
    public private(set) var revision: Int64
    public private(set) var fingerprint: String?

    public init(revision: Int64 = 0, fingerprint: String? = nil) { self.revision = revision; self.fingerprint = fingerprint }

    public mutating func next(records: [SleepRecord], steps: [StepsDay], selectedSource: String?) -> Int64 {
        let fp = Self.fingerprintOf(records: records, steps: steps, selectedSource: selectedSource)
        if let old = fingerprint, old != fp { revision += 1 }
        fingerprint = fp
        return revision
    }

    public static func fingerprintOf(records: [SleepRecord], steps: [StepsDay], selectedSource: String?) -> String {
        let parts = records.map { String(describing: $0) }.sorted(by: utf16Less)
            + steps.map { String(describing: $0) }.sorted(by: utf16Less) + [selectedSource ?? "-"]
        return (try? Jcs.digest(.array(parts.map { .string($0) }))) ?? ""
    }
}
