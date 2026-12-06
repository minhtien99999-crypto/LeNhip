import Foundation

/// Giá trị JSON tối thiểu, không thư viện ngoài. Dùng cho JCS (RFC 8785), đọc fixture và tệp xuất cục bộ.
/// Số luôn là Double như ECMAScript. Chuỗi Swift không chứa được surrogate lẻ: «\uD800» lẻ trong JSON bị từ chối khi phân tích.
public indirect enum Json: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([Json])
    /// Cặp khóa và giá trị theo thứ tự đọc; JCS tự xếp lại khóa.
    case object([(String, Json)])

    public static func == (a: Json, b: Json) -> Bool {
        switch (a, b) {
        case (.null, .null): return true
        case let (.bool(x), .bool(y)): return x == y
        case let (.number(x), .number(y)): return x == y
        case let (.string(x), .string(y)): return x == y
        case let (.array(x), .array(y)): return x == y
        case let (.object(x), .object(y)):
            // So theo nghĩa JSON: không phụ thuộc thứ tự khóa.
            guard x.count == y.count else { return false }
            let dy = Dictionary(y, uniquingKeysWith: { f, _ in f })
            return x.allSatisfy { k, v in dy[k] == v }
        default: return false
        }
    }

    public subscript(key: String) -> Json? {
        if case let .object(fields) = self { return fields.first { $0.0 == key }?.1 }
        return nil
    }

    public var stringValue: String? { if case let .string(s) = self { return s }; return nil }
    public var doubleValue: Double? { if case let .number(d) = self { return d }; return nil }
    public var arrayValue: [Json]? { if case let .array(a) = self { return a }; return nil }

    public static func of(_ s: String?) -> Json { s.map { .string($0) } ?? .null }
    public static func of(_ n: Int64?) -> Json { n.map { .number(Double($0)) } ?? .null }
    public static func of(_ n: Int) -> Json { .number(Double(n)) }
    public static func of(_ b: Bool) -> Json { .bool(b) }

    public struct ParseError: Error, CustomStringConvertible {
        public let description: String
    }

    /// Phân tích JSON chặt (RFC 8259).
    public static func parse(_ text: String) throws -> Json {
        var p = Parser(Array(text.utf16))
        p.ws()
        let v = try p.value(depth: 0)
        p.ws()
        guard p.i == p.s.count else { throw ParseError(description: "JSON: thừa ký tự ở vị trí \(p.i)") }
        return v
    }

    private struct Parser {
        let s: [UInt16]
        var i = 0
        init(_ s: [UInt16]) { self.s = s }

        static let quote: UInt16 = 0x22, backslash: UInt16 = 0x5C

        mutating func ws() {
            while i < s.count, [0x20, 0x09, 0x0A, 0x0D].contains(s[i]) { i += 1 }
        }

        func fail(_ m: String) -> ParseError { ParseError(description: "JSON: \(m) ở vị trí \(i)") }

        mutating func value(depth: Int) throws -> Json {
            guard depth <= 256 else { throw fail("lồng quá sâu") }
            guard i < s.count else { throw fail("hết dữ liệu") }
            switch s[i] {
            case 0x7B: return try object(depth)
            case 0x5B: return try array(depth)
            case Parser.quote: return .string(try string())
            case 0x74: return try literal("true", .bool(true))
            case 0x66: return try literal("false", .bool(false))
            case 0x6E: return try literal("null", .null)
            default: return try number()
            }
        }

        mutating func literal(_ word: String, _ v: Json) throws -> Json {
            let w = Array(word.utf16)
            guard i + w.count <= s.count, Array(s[i..<i + w.count]) == w else { throw fail("ký tự lạ") }
            i += w.count
            return v
        }

        mutating func expect(_ c: UInt16, _ m: String) throws {
            guard i < s.count, s[i] == c else { throw fail(m) }
            i += 1
        }

        mutating func object(_ depth: Int) throws -> Json {
            i += 1
            var out: [(String, Json)] = []
            ws()
            if i < s.count, s[i] == 0x7D { i += 1; return .object(out) }
            while true {
                ws()
                guard i < s.count, s[i] == Parser.quote else { throw fail("cần khóa") }
                let k = try string()
                ws()
                try expect(0x3A, "cần ':'")
                ws()
                if out.contains(where: { $0.0 == k }) { throw fail("khóa trùng \(k)") }
                out.append((k, try value(depth: depth + 1)))
                ws()
                guard i < s.count else { throw fail("hết dữ liệu") }
                if s[i] == 0x2C { i += 1; continue }
                try expect(0x7D, "cần '}'")
                return .object(out)
            }
        }

        mutating func array(_ depth: Int) throws -> Json {
            i += 1
            var out: [Json] = []
            ws()
            if i < s.count, s[i] == 0x5D { i += 1; return .array(out) }
            while true {
                ws()
                out.append(try value(depth: depth + 1))
                ws()
                guard i < s.count else { throw fail("hết dữ liệu") }
                if s[i] == 0x2C { i += 1; continue }
                try expect(0x5D, "cần ']'")
                return .array(out)
            }
        }

        mutating func string() throws -> String {
            i += 1
            var units: [UInt16] = []
            while true {
                guard i < s.count else { throw fail("chuỗi chưa đóng") }
                let c = s[i]; i += 1
                if c == Parser.quote { break }
                if c == Parser.backslash {
                    guard i < s.count else { throw fail("chuỗi chưa đóng") }
                    let e = s[i]; i += 1
                    switch e {
                    case 0x22, 0x5C, 0x2F: units.append(e)
                    case 0x62: units.append(0x08)
                    case 0x66: units.append(0x0C)
                    case 0x6E: units.append(0x0A)
                    case 0x72: units.append(0x0D)
                    case 0x74: units.append(0x09)
                    case 0x75:
                        guard i + 4 <= s.count,
                              let u = UInt16(String(decoding: s[i..<i + 4], as: UTF16.self), radix: 16) else { throw fail("\\u thiếu chữ số") }
                        units.append(u); i += 4
                    default: throw fail("thoát lạ")
                    }
                } else if c < 0x20 {
                    throw fail("ký tự điều khiển trong chuỗi")
                } else {
                    units.append(c)
                }
            }
            // Từ chối surrogate lẻ: String của Swift sẽ âm thầm thay bằng U+FFFD.
            var k = 0
            while k < units.count {
                let u = units[k]
                if UTF16.isLeadSurrogate(u) {
                    guard k + 1 < units.count, UTF16.isTrailSurrogate(units[k + 1]) else { throw fail("surrogate lẻ") }
                    k += 2
                } else if UTF16.isTrailSurrogate(u) {
                    throw fail("surrogate lẻ")
                } else { k += 1 }
            }
            return String(decoding: units, as: UTF16.self)
        }

        mutating func number() throws -> Json {
            let start = i
            func digits() -> Int { let b = i; while i < s.count, s[i] >= 0x30, s[i] <= 0x39 { i += 1 }; return i - b }
            if i < s.count, s[i] == 0x2D { i += 1 }
            guard i < s.count else { throw fail("số sai") }
            if s[i] == 0x30 { i += 1 } else if digits() == 0 { throw fail("số sai") }
            if i < s.count, s[i] == 0x2E { i += 1; if digits() == 0 { throw fail("số sai") } }
            if i < s.count, s[i] == 0x65 || s[i] == 0x45 {
                i += 1
                if i < s.count, s[i] == 0x2B || s[i] == 0x2D { i += 1 }
                if digits() == 0 { throw fail("số sai") }
            }
            let text = String(decoding: s[start..<i], as: UTF16.self)
            guard let d = Double(text) else { throw fail("số sai") }
            return .number(d)
        }
    }
}
