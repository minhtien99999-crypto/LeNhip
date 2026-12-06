import Foundation
import HealthKit
import LeNhipCore

/// HealthSource trên HealthKit (LNH-D01). Chỉ đọc, chỉ ở foreground, chỉ cửa sổ 8 ngày local.
/// Bước chân dùng thống kê cộng dồn theo ngày của HealthKit (đã khử trùng nguồn); giấc ngủ đọc mẫu sleepAnalysis thô và tính bằng
/// LNH-SLEEP-1 chung. HealthKit không cho app biết quyền đọc bị từ chối: khi đó truy vấn trả rỗng và bản tóm tắt nói «thiếu» trung tính.
final class HealthKitSource: HealthSource, @unchecked Sendable {
    private let store = HKHealthStore()
    private let prefs: LocalPrefs

    init(prefs: LocalPrefs) { self.prefs = prefs }

    func availability() async -> Availability {
        HKHealthStore.isHealthDataAvailable() ? .AVAILABLE : .OS_UNSUPPORTED
    }

    static func objectType(_ t: HealthType) -> HKObjectType {
        switch t {
        case .STEPS: return HKQuantityType(.stepCount)
        case .SLEEP: return HKCategoryType(.sleepAnalysis)
        }
    }

    /// Trả true khi luồng xin quyền đã xong; không có nghĩa là quyền đã được cấp.
    func requestReadAccess(_ types: Set<HealthType>) async -> Bool {
        do {
            try await store.requestAuthorization(toShare: [], read: Set(types.map(Self.objectType)))
            return true
        } catch {
            return false
        }
    }

    func readWindow(analysisZone: String, nowMs: Int64, types: Set<HealthType>) async throws -> SleepInput {
        let today = Zone.localDate(nowMs, analysisZone)
        let now = Date(timeIntervalSince1970: Double(nowMs) / 1000)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: analysisZone)!
        func startOf(_ date: String) -> Date {
            let p = date.split(separator: "-").map { Int($0)! }
            return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))!
        }
        let records = types.contains(.SLEEP) ? try await readSleep(from: startOf(Zone.addDays(today, -8)), to: now) : []
        let steps = types.contains(.STEPS) ? try await readSteps(from: startOf(Zone.addDays(today, -7)), to: now, calendar: cal, zone: analysisZone) : []
        let selected = prefs.selectedSource
        var counter = RevisionCounter(revision: prefs.revision, fingerprint: prefs.fingerprint)
        let revision = counter.next(records: records, steps: steps, selectedSource: selected)
        prefs.revision = counter.revision
        prefs.fingerprint = counter.fingerprint
        return SleepInput(analysisZone: analysisZone, now: Zone.iso(nowMs), selectedSource: selected, sourceRevision: revision, records: records, steps: steps)
    }

    private static func ms(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded(.down)) }

    static func valueName(_ raw: Int) -> String {
        switch HKCategoryValueSleepAnalysis(rawValue: raw) {
        case .inBed: return "inBed"
        case .asleepUnspecified: return "asleepUnspecified"
        case .awake: return "awake"
        case .asleepCore: return "asleepCore"
        case .asleepDeep: return "asleepDeep"
        case .asleepREM: return "asleepREM"
        default: return "value_\(raw)" // giá trị mới của nền tảng: LNH-SLEEP-1 gắn cờ UNKNOWN_VALUE, không đoán
        }
    }

    private func readSleep(from: Date, to: Date) async throws -> [SleepRecord] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return try await descriptor.result(for: store).map { s in
            .ios(id: s.uuid.uuidString, source: s.sourceRevision.source.bundleIdentifier, value: Self.valueName(s.value),
                 start: Zone.iso(Self.ms(s.startDate)), end: Zone.iso(Self.ms(s.endDate)))
        }
    }

    private func readSteps(from: Date, to: Date, calendar: Calendar, zone: String) async throws -> [StepsDay] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: predicate),
            options: .cumulativeSum, anchorDate: from, intervalComponents: DateComponents(day: 1))
        let collection = try await descriptor.result(for: store)
        var out: [StepsDay] = []
        collection.enumerateStatistics(from: from, to: to) { stats, _ in
            // Không có mẫu giữ là thiếu (nil); 0 có provenance là quan sát (SRS V1.1 §06).
            let count = stats.sumQuantity().map { Int64($0.doubleValue(for: .count()).rounded()) }
            out.append(StepsDay(localDate: Zone.localDate(Self.ms(stats.startDate), zone), count: count,
                                provenance: count == nil ? nil : "PLATFORM_AGGREGATE"))
        }
        return out
    }

    func exportLocalData() -> Json { prefs.export() }
    func eraseCache() { prefs.erase() }
}
