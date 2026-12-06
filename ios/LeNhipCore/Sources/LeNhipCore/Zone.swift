import Foundation

/// Bản port của web/shared/zone.js. Thời điểm là mili giây UTC (Int64); ngày local là chuỗi YYYY-MM-DD.
/// Múi đọc từ tzdata của hệ điều hành qua TimeZone, không phải ICU của trình duyệt.
public enum Zone {
    private static let available = Set(TimeZone.knownTimeZoneIdentifiers)

    /// Chỉ nhận tên IANA (không nhận độ lệch như "+07"), giống bộ lọc của zone.js.
    public static func isValidZone(_ zone: String?) -> Bool {
        guard let zone, (1...64).contains(zone.utf16.count) else { return false }
        let allowed = zone.unicodeScalars.allSatisfy { c in
            (c >= "A" && c <= "Z") || (c >= "a" && c <= "z") || (c >= "0" && c <= "9") || c == "_" || c == "+" || c == "-" || c == "/"
        }
        guard allowed else { return false }
        return (available.contains(zone) || zone == "UTC") && TimeZone(identifier: zone) != nil
    }

    static func floorDiv(_ a: Int64, _ b: Int64) -> Int64 { let q = a / b; return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q }

    /// Ngày Gregory từ số ngày kể từ 1970-01-01 (thuật toán civil_from_days của H. Hinnant).
    static func civil(_ days: Int64) -> (y: Int64, m: Int64, d: Int64) {
        let z = days + 719_468
        let era = floorDiv(z, 146_097)
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    /// Số ngày kể từ 1970-01-01 của một ngày Gregory (days_from_civil).
    static func days(_ y0: Int64, _ m: Int64, _ d: Int64) -> Int64 {
        let y = m <= 2 ? y0 - 1 : y0
        let era = floorDiv(y, 400)
        let yoe = y - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func daysInMonth(_ y: Int64, _ m: Int64) -> Int64 {
        switch m {
        case 2: return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    static func pad(_ n: Int64, _ w: Int) -> String {
        let s = String(n)
        return s.count >= w ? s : String(repeating: "0", count: w - s.count) + s
    }

    static func format(_ c: (y: Int64, m: Int64, d: Int64)) -> String { "\(pad(c.y, 4))-\(pad(c.m, 2))-\(pad(c.d, 2))" }

    /// Ngày local chứa thời điểm ms trong múi zone.
    public static func localDate(_ ms: Int64, _ zone: String) -> String {
        let tz = TimeZone(identifier: zone)!
        let offset = Int64(tz.secondsFromGMT(for: Date(timeIntervalSince1970: Double(floorDiv(ms, 1000))))) * 1000
        return format(civil(floorDiv(ms + offset, 86_400_000)))
    }

    static func parseDate(_ date: String) -> (Int64, Int64, Int64)? {
        let p = date.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2,
              p.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let y = Int64(p[0]), let m = Int64(p[1]), let d = Int64(p[2]) else { return nil }
        return (y, m, d)
    }

    /// Cộng n ngày vào một ngày local (lịch Gregory, không phụ thuộc múi). Ngày tràn tháng cuộn như Date.UTC.
    public static func addDays(_ date: String, _ n: Int64) -> String {
        guard let (y, m, d) = parseDate(date) else { preconditionFailure("Ngày không hợp lệ") }
        return format(civil(days(y, m, 1) + d - 1 + n))
    }

    /// RFC 3339 có múi (Z hoặc ±hh:mm) sang mili giây UTC; nil khi sai (zone.js trả NaN). Giữ đúng hành vi của zone.js,
    /// kể cả: phần lẻ giây lấy floor(Number(frac) × 1000); năm 0000–0099 bị Date.UTC hiểu là 1900–1999.
    public static func parseInstant(_ s: String?) -> Int64? {
        guard let s else { return nil }
        let u = Array(s.utf8)
        func num(_ a: Int, _ b: Int) -> Int64? {
            guard b <= u.count, a < b else { return nil }
            var v: Int64 = 0
            for c in u[a..<b] { guard c >= 0x30, c <= 0x39 else { return nil }; v = v * 10 + Int64(c - 0x30) }
            return v
        }
        func at(_ i: Int, _ c: Character) -> Bool { i < u.count && u[i] == c.asciiValue! }
        guard u.count >= 20, let y0 = num(0, 4), at(4, "-"), let mo = num(5, 7), at(7, "-"), let d = num(8, 10), at(10, "T"),
              let h = num(11, 13), at(13, ":"), let mi = num(14, 16), at(16, ":"), let se = num(17, 19) else { return nil }
        var i = 19
        var frac: String? = nil
        if at(i, ".") {
            var j = i + 1
            while j < u.count, u[j] >= 0x30, u[j] <= 0x39 { j += 1 }
            let n = j - i - 1
            guard (1...9).contains(n) else { return nil }
            frac = "0" + String(decoding: u[i..<j], as: UTF8.self)
            i = j
        }
        var offsetMin: Int64 = 0
        if at(i, "Z") {
            i += 1
        } else if at(i, "+") || at(i, "-") {
            let sign: Int64 = at(i, "-") ? -1 : 1
            guard let oh = num(i + 1, i + 3), at(i + 3, ":"), let om = num(i + 4, i + 6) else { return nil }
            i += 6
            if oh > 23 || om > 59 { return nil }
            offsetMin = sign * (oh * 60 + om)
        } else { return nil }
        guard i == u.count else { return nil }
        if mo < 1 || mo > 12 || d < 1 || d > 31 || h > 23 || mi > 59 || se > 59 { return nil }
        let y = (0...99).contains(y0) ? y0 + 1900 : y0
        if d > daysInMonth(y, mo) { return nil }
        var ms = days(y, mo, d) * 86_400_000 + (h * 3600 + mi * 60 + se) * 1000
        if let frac { ms += Int64((Double(frac)! * 1000).rounded(.down)) }
        ms -= offsetMin * 60_000
        return ms
    }

    /// Như Date.prototype.toISOString: YYYY-MM-DDTHH:mm:ss.sssZ.
    public static func iso(_ ms: Int64) -> String {
        let day = floorDiv(ms, 86_400_000)
        let rest = ms - day * 86_400_000
        let c = civil(day)
        return "\(format(c))T\(pad(rest / 3_600_000, 2)):\(pad(rest / 60_000 % 60, 2)):\(pad(rest / 1000 % 60, 2)).\(pad(rest % 1000, 3))Z"
    }
}
