import Foundation

// LNH-SLEEP-1 trên iOS: bản port từng dòng của web/shared/sleep.js (bản tham chiếu). Kết quả phải trùng từng trường với
// contracts/fixtures/sleep/S01–S16.json; kiểm ở FixturesTests. Không đổi quy tắc ở đây mà không đổi bản tham chiếu, fixture và
// algorithm_version cùng lúc.
//
// Quy tắc (LNH-T07 đến LNH-T10): mốc thời gian là mili giây UTC, khoảng nửa mở [start, end); một nguồn, không gộp; hợp asleep,
// trừ awake cùng nguồn (inBed không trừ); episode gom khối cách nhau ≤ 90 phút, thuộc ngày local chứa thời điểm kết thúc;
// episode > 24 giờ là lỗi dữ liệu; episode chính dài nhất (hòa: kết thúc muộn hơn); trung bình cần ≥ 4 trong 7 ngày đã kết thúc.

public enum SleepAlgorithm {
    public static let version = "LNH-SLEEP-1"
    public static let episodeGapMs: Int64 = 90 * 60_000
    public static let maxEpisodeMs: Int64 = 24 * 3_600_000
    public static let completedDays = 7
    public static let minObservedDays = 4
}

private let iosAsleep: Set<String> = ["asleepUnspecified", "asleepCore", "asleepDeep", "asleepREM"]
private let iosAwake: Set<String> = ["awake"]
private let iosIgnored: Set<String> = ["inBed"]
private let androidAsleep: Set<String> = ["SLEEPING", "LIGHT", "DEEP", "REM"]
private let androidAwake: Set<String> = ["AWAKE", "AWAKE_IN_BED", "OUT_OF_BED"]
private let androidIgnored: Set<String> = ["UNKNOWN"]

/// So sánh chuỗi theo đơn vị mã UTF-16, như toán tử < của JavaScript (String < của Swift so theo Unicode chuẩn hóa).
public func utf16Less(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

/// Bản ghi giấc ngủ thô từ nguồn của hệ điều hành. Thời điểm là chuỗi RFC 3339 như trong fixture.
public enum SleepRecord: Equatable, Sendable {
    /// Mẫu HKCategoryTypeIdentifier.sleepAnalysis; value là tên của HKCategoryValueSleepAnalysis.
    case ios(id: String, source: String, value: String, start: String, end: String)
    /// SleepSessionRecord của Health Connect (chỉ gặp khi chạy fixture chung trên iOS).
    case androidSession(id: String, source: String, start: String, end: String, stages: [Stage])
    /// Bản ghi có platform hay type lạ: bị bỏ với cờ UNKNOWN_PLATFORM.
    case unknown(id: String, source: String)

    public struct Stage: Equatable, Sendable {
        public let stage: String, start: String, end: String
        public init(stage: String, start: String, end: String) { self.stage = stage; self.start = start; self.end = end }
    }

    public var id: String {
        switch self { case let .ios(id, _, _, _, _), let .androidSession(id, _, _, _, _), let .unknown(id, _): return id }
    }
}

/// Bước chân theo ngày local. count nil là thiếu; 0 chỉ là quan sát khi có provenance.
public struct StepsDay: Equatable, Sendable {
    public let localDate: String
    public let count: Int64?
    public let provenance: String?
    public init(localDate: String, count: Int64?, provenance: String?) { self.localDate = localDate; self.count = count; self.provenance = provenance }
}

public struct SleepInput: Equatable, Sendable {
    public var analysisZone: String
    public var now: String
    public var selectedSource: String?
    public var sourceRevision: Int64
    public var records: [SleepRecord]
    public var steps: [StepsDay]
    public init(analysisZone: String, now: String, selectedSource: String?, sourceRevision: Int64, records: [SleepRecord], steps: [StepsDay] = []) {
        self.analysisZone = analysisZone; self.now = now; self.selectedSource = selectedSource
        self.sourceRevision = sourceRevision; self.records = records; self.steps = steps
    }
}

public struct Flag: Equatable, Sendable { public let record: String, code: String }
public enum Selection: String, Sendable { case USER, MOST_RECENT_NEEDS_CONFIRMATION, NONE }
public struct SourceChoice: Equatable, Sendable { public let id: String?, selection: Selection }
public enum SourceStatus: String, Sendable { case OBSERVED, DATA_ERROR, DURATION_UNKNOWN, MISSING }
public enum EpisodeRole: String, Sendable { case MAIN, SECONDARY, ERROR }

public struct HealthDay: Equatable, Sendable {
    public let localDate: String, zone: String, sourceStatus: SourceStatus
    public let steps: Int64?, sleepSeconds: Int64?
    public var coverageDays: Int
    public let computedAt: String, algorithmVersion: String, sourceRevision: Int64, complete: Bool
}

public struct EpisodeRow: Equatable, Sendable {
    public let localDate: String, role: EpisodeRole, start: String, end: String, asleepSeconds: Int64, error: String?
}

public struct HealthSummary: Equatable, Sendable {
    public let today: String, completedDays: Int, sleepObservedDays: Int, sleepAverageSeconds: Int64?
    public let stepsObservedDays: Int, stepsAverage: Int64?
}

public struct HealthDays: Equatable, Sendable {
    public let algorithmVersion: String, analysisZone: String, computedAt: String, sourceRevision: Int64
    public let source: SourceChoice, cacheKey: String
    public let days: [HealthDay], episodes: [EpisodeRow], summary: HealthSummary, flags: [Flag]

    /// Cùng dạng JSON với kết quả của computeHealthDays() trong sleep.js (tên trường snake_case).
    public func toJson() -> Json {
        .object([
            ("algorithm_version", .of(algorithmVersion)), ("analysis_zone", .of(analysisZone)), ("computed_at", .of(computedAt)),
            ("source_revision", .of(sourceRevision)),
            ("source", .object([("id", .of(source.id)), ("selection", .of(source.selection.rawValue))])),
            ("cache_key", .of(cacheKey)),
            ("days", .array(days.map { d in .object([
                ("local_date", .of(d.localDate)), ("zone", .of(d.zone)), ("source_status", .of(d.sourceStatus.rawValue)),
                ("steps", .of(d.steps)), ("sleep_seconds", .of(d.sleepSeconds)), ("coverage_days", .of(d.coverageDays)),
                ("computed_at", .of(d.computedAt)), ("algorithm_version", .of(d.algorithmVersion)),
                ("source_revision", .of(d.sourceRevision)), ("complete", .of(d.complete)),
            ]) })),
            ("episodes", .array(episodes.map { e in .object([
                ("local_date", .of(e.localDate)), ("role", .of(e.role.rawValue)), ("start", .of(e.start)), ("end", .of(e.end)),
                ("asleep_seconds", .of(e.asleepSeconds)), ("error", .of(e.error)),
            ]) })),
            ("summary", .object([
                ("today", .of(summary.today)), ("completed_days", .of(summary.completedDays)),
                ("sleep_observed_days", .of(summary.sleepObservedDays)), ("sleep_average_seconds", .of(summary.sleepAverageSeconds)),
                ("steps_observed_days", .of(summary.stepsObservedDays)), ("steps_average", .of(summary.stepsAverage)),
            ])),
            ("flags", .array(flags.map { .object([("record", .of($0.record)), ("code", .of($0.code))]) })),
        ])
    }
}

public enum SleepError: Error, Equatable { case invalidZone, invalidNow, invalidRevision }

private typealias Span = (start: Int64, end: Int64)

private struct Spans { var asleep: [Span] = [], awake: [Span] = [], stageless: [Span] = [] }

private final class Episode {
    let start: Int64
    var end: Int64, asleep: Int64
    var date = "", error: String? = nil
    init(start: Int64, end: Int64, asleep: Int64) { self.start = start; self.end = end; self.asleep = asleep }
}

public enum Sleep {
    private static func union(_ spans: [Span]) -> [Span] {
        let sorted = spans.sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        var out: [Span] = []
        for sp in sorted {
            if let last = out.last, sp.start <= last.end { out[out.count - 1].end = max(last.end, sp.end) } else { out.append(sp) }
        }
        return out
    }

    private static func subtract(_ blocks: [Span], _ cuts: [Span]) -> [Span] {
        var out: [Span] = []
        for (bs, be) in blocks {
            var cursor = bs
            for (cs, ce) in cuts {
                if ce <= cursor || cs >= be { continue }
                if cs > cursor { out.append((cursor, cs)) }
                cursor = max(cursor, ce)
                if cursor >= be { break }
            }
            if cursor < be { out.append((cursor, be)) }
        }
        return out
    }

    private static func span(_ id: String, _ start: String, _ end: String, _ flags: inout [Flag]) -> Span? {
        guard let s = Zone.parseInstant(start), let e = Zone.parseInstant(end) else {
            flags.append(Flag(record: id, code: "INVALID_TIME")); return nil
        }
        if e <= s { flags.append(Flag(record: id, code: "END_NOT_AFTER_START")); return nil }
        return (s, e)
    }

    private static func classify(_ records: [SleepRecord], _ flags: inout [Flag]) -> [String: Spans] {
        var by: [String: Spans] = [:]
        for r in records {
            switch r {
            case let .ios(id, source, value, start, end):
                if iosIgnored.contains(value) { continue }
                let asleep = iosAsleep.contains(value)
                if !asleep && !iosAwake.contains(value) { flags.append(Flag(record: id, code: "UNKNOWN_VALUE")); continue }
                guard let sp = span(id, start, end, &flags) else { continue }
                if asleep { by[source, default: Spans()].asleep.append(sp) } else { by[source, default: Spans()].awake.append(sp) }
            case let .androidSession(id, source, start, end, stages):
                guard let session = span(id, start, end, &flags) else { continue }
                if stages.isEmpty { by[source, default: Spans()].stageless.append(session); continue }
                for (i, st) in stages.enumerated() {
                    let sid = "\(id)#\(i)"
                    if androidIgnored.contains(st.stage) { continue }
                    let asleep = androidAsleep.contains(st.stage)
                    if !asleep && !androidAwake.contains(st.stage) { flags.append(Flag(record: sid, code: "UNKNOWN_VALUE")); continue }
                    guard let sp = span(sid, st.start, st.end, &flags) else { continue }
                    if asleep { by[source, default: Spans()].asleep.append(sp) } else { by[source, default: Spans()].awake.append(sp) }
                }
            case let .unknown(id, _):
                flags.append(Flag(record: id, code: "UNKNOWN_PLATFORM"))
            }
        }
        return by
    }

    private static func chooseSource(_ by: [String: Spans], _ selected: String?) -> SourceChoice {
        if let selected, !selected.isEmpty { return SourceChoice(id: selected, selection: .USER) }
        let ordered = by.sorted { utf16Less($0.key, $1.key) }
        func latest(_ pick: (Spans) -> [Span]) -> String? {
            var best: String? = nil
            var bestEnd = Int64.min
            for (source, v) in ordered { for sp in pick(v) where best == nil || sp.end > bestEnd { best = source; bestEnd = sp.end } }
            return best
        }
        if let id = latest({ $0.asleep }) ?? latest({ $0.stageless }) { return SourceChoice(id: id, selection: .MOST_RECENT_NEEDS_CONFIRMATION) }
        return SourceChoice(id: nil, selection: .NONE)
    }

    private static func episodes(_ blocks: [Span], _ zone: String) -> [Episode] {
        var out: [Episode] = []
        var cur: Episode? = nil
        for (s, e) in blocks {
            if let c = cur, s - c.end <= SleepAlgorithm.episodeGapMs {
                c.end = e
                c.asleep += e - s
            } else {
                if let c = cur { out.append(c) }
                cur = Episode(start: s, end: e, asleep: e - s)
            }
        }
        if let c = cur { out.append(c) }
        for ep in out {
            ep.date = Zone.localDate(ep.end, zone)
            if ep.end - ep.start > SleepAlgorithm.maxEpisodeMs { ep.error = "EPISODE_OVER_24H" }
        }
        return out
    }

    private static func roundedMean(_ v: [Int64]) -> Int64 {
        Int64((Double(v.reduce(0, +)) / Double(v.count) + 0.5).rounded(.down))
    }

    /// Tính chuỗi HealthDay cho 7 ngày đã kết thúc và hôm nay.
    public static func computeHealthDays(_ input: SleepInput) throws -> HealthDays {
        let zone = input.analysisZone
        guard Zone.isValidZone(zone) else { throw SleepError.invalidZone }
        guard let now = Zone.parseInstant(input.now) else { throw SleepError.invalidNow }
        guard input.sourceRevision >= 0 else { throw SleepError.invalidRevision }
        var flags: [Flag] = []
        let by = classify(input.records, &flags)
        let source = chooseSource(by, input.selectedSource)
        let data = source.id.flatMap { by[$0] } ?? Spans()
        let blocks = subtract(union(data.asleep), union(data.awake))
        let eps = episodes(blocks, zone)
        let stagelessDays = Set(data.stageless.map { Zone.localDate($0.end, zone) })

        let today = Zone.localDate(now, zone)
        let dates = (1...SleepAlgorithm.completedDays).reversed().map { Zone.addDays(today, -Int64($0)) } + [today]

        var steps: [String: Int64?] = [:]
        for s in input.steps {
            let ok = (s.count ?? -1) >= 0 && !(s.provenance ?? "").isEmpty
            steps[s.localDate] = .some(ok ? s.count : nil)
        }

        let computedAt = Zone.iso(now)
        var episodeRows: [EpisodeRow] = []
        var rows: [HealthDay] = dates.map { date in
            let onDay = eps.filter { $0.date == date }
            var main: Episode? = nil
            for e in onDay where e.error == nil {
                if let m = main, !(e.asleep > m.asleep || (e.asleep == m.asleep && e.end > m.end)) { continue }
                main = e
            }
            // Sắp xếp ổn định theo end như Array.prototype.sort.
            let ordered = onDay.enumerated().sorted { $0.element.end != $1.element.end ? $0.element.end < $1.element.end : $0.offset < $1.offset }
            for (_, e) in ordered {
                episodeRows.append(EpisodeRow(
                    localDate: date, role: e.error != nil ? .ERROR : (e === main ? .MAIN : .SECONDARY),
                    start: Zone.iso(e.start), end: Zone.iso(e.end), asleepSeconds: e.asleep / 1000, error: e.error))
            }
            let status: SourceStatus = main != nil ? .OBSERVED
                : onDay.contains(where: { $0.error != nil }) ? .DATA_ERROR
                : stagelessDays.contains(date) ? .DURATION_UNKNOWN : .MISSING
            return HealthDay(
                localDate: date, zone: zone, sourceStatus: status, steps: steps[date] ?? nil,
                sleepSeconds: main.map { $0.asleep / 1000 }, coverageDays: 0, computedAt: computedAt,
                algorithmVersion: SleepAlgorithm.version, sourceRevision: input.sourceRevision, complete: date != today)
        }

        let completed = rows.filter { $0.complete }
        let sleepObserved = completed.filter { $0.sourceStatus == .OBSERVED }.compactMap { $0.sleepSeconds }
        let stepsObserved = completed.compactMap { $0.steps }
        for i in rows.indices { rows[i].coverageDays = sleepObserved.count }

        return HealthDays(
            algorithmVersion: SleepAlgorithm.version, analysisZone: zone, computedAt: computedAt, sourceRevision: input.sourceRevision,
            source: source,
            cacheKey: [SleepAlgorithm.version, zone, source.id ?? "-", String(input.sourceRevision), today].joined(separator: "|"),
            days: rows, episodes: episodeRows,
            summary: HealthSummary(
                today: today, completedDays: SleepAlgorithm.completedDays,
                sleepObservedDays: sleepObserved.count,
                sleepAverageSeconds: sleepObserved.count >= SleepAlgorithm.minObservedDays ? roundedMean(sleepObserved) : nil,
                stepsObservedDays: stepsObserved.count,
                stepsAverage: stepsObserved.count >= SleepAlgorithm.minObservedDays ? roundedMean(stepsObserved) : nil),
            flags: flags)
    }

    /// Đọc đầu vào dạng JSON của fixture (cùng tên trường với sleep.js).
    public static func input(fromJson j: Json) -> SleepInput {
        func str(_ v: Json?, _ k: String) -> String { v?[k]?.stringValue ?? "" }
        func int(_ d: Double?) -> Int64? { guard let d, d == d.rounded(.down), abs(d) < 9.0e15 else { return nil }; return Int64(d) }
        return SleepInput(
            analysisZone: str(j, "analysis_zone"), now: str(j, "now"), selectedSource: j["selected_source"]?.stringValue,
            sourceRevision: int(j["source_revision"]?.doubleValue) ?? -1,
            records: (j["records"]?.arrayValue ?? []).map { r in
                let id = str(r, "id"), source = str(r, "source")
                switch (r["platform"]?.stringValue, r["type"]?.stringValue) {
                case ("ios", _): return .ios(id: id, source: source, value: str(r, "value"), start: str(r, "start"), end: str(r, "end"))
                case ("android", "session"):
                    return .androidSession(id: id, source: source, start: str(r, "start"), end: str(r, "end"),
                        stages: (r["stages"]?.arrayValue ?? []).map { .init(stage: str($0, "stage"), start: str($0, "start"), end: str($0, "end")) })
                default: return .unknown(id: id, source: source)
                }
            },
            steps: (j["steps"]?.arrayValue ?? []).map {
                StepsDay(localDate: str($0, "local_date"), count: int($0["count"]?.doubleValue), provenance: $0["provenance"]?.stringValue)
            })
    }
}
