import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// RFC 8785 (JCS), bản port của web/shared/jcs.js; chạy cùng contracts/fixtures/jcs-vectors.json.
/// Khóa xếp theo đơn vị mã UTF-16, số in như Number.prototype.toString của ECMAScript, chuỗi thoát như JSON.stringify.
public enum Jcs {
    public enum JcsError: Error, Equatable { case nonFinite, tooDeep }
    private static let maxDepth = 64

    public static func canonicalize(_ v: Json) throws -> String {
        var out = ""
        try write(v, 0, &out)
        return out
    }

    /// SHA-256 trên byte UTF-8 của dạng JCS, base64url không padding.
    public static func digest(_ v: Json) throws -> String {
        let bytes = Array(try canonicalize(v).utf8)
        return base64url(sha256(bytes))
    }

    public static func base64url(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    public static func sha256(_ bytes: [UInt8]) -> [UInt8] {
        #if canImport(CryptoKit)
        return Array(SHA256.hash(data: bytes))
        #else
        return SHA256Fallback.hash(bytes)
        #endif
    }

    private static func write(_ v: Json, _ depth: Int, _ out: inout String) throws {
        guard depth <= maxDepth else { throw JcsError.tooDeep }
        switch v {
        case .null: out += "null"
        case let .bool(b): out += b ? "true" : "false"
        case let .number(d): out += try number(d)
        case let .string(s): string(s, &out)
        case let .array(items):
            out += "["
            for (i, x) in items.enumerated() { if i > 0 { out += "," }; try write(x, depth + 1, &out) }
            out += "]"
        case let .object(fields):
            out += "{"
            for (i, (k, x)) in fields.sorted(by: { utf16Less($0.0, $1.0) }).enumerated() {
                if i > 0 { out += "," }
                string(k, &out)
                out += ":"
                try write(x, depth + 1, &out)
            }
            out += "}"
        }
    }

    private static func string(_ s: String, _ out: inout String) {
        out += "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 {
                    let h = String(u.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - h.count) + h
                } else { out.unicodeScalars.append(u) }
            }
        }
        out += "\""
    }

    /// Number::toString của ECMAScript (ECMA-262 §6.1.6.1.20). Chữ số lấy từ description của Double, vốn là dạng thập phân
    /// ngắn nhất đọc lại đúng và gần giá trị nhất (SwiftDtoa); chỉ đổi cách đặt dấu chấm và số mũ.
    public static func number(_ d: Double) throws -> String {
        guard d.isFinite else { throw JcsError.nonFinite }
        if d == 0 { return "0" }
        if d < 0 { return "-" + (try number(-d)) }
        let desc = d.description.lowercased()
        let parts = desc.split(separator: "e", omittingEmptySubsequences: false)
        let exp = parts.count == 2 ? Int(parts[1])! : 0
        let mant = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(mant[0]), fracPart = mant.count > 1 ? String(mant[1]) : ""
        var digits = Array(intPart + fracPart)
        var point = intPart.count
        while digits.first == "0" { digits.removeFirst(); point -= 1 }
        while digits.last == "0" { digits.removeLast() }
        let s = String(digits), k = digits.count, n = point + exp // giá trị = 0.s × 10^n
        if k <= n && n <= 21 { return s + String(repeating: "0", count: n - k) }
        if 0 < n && n <= 21 { return String(digits[0..<n]) + "." + String(digits[n...]) }
        if -6 < n && n <= 0 { return "0." + String(repeating: "0", count: -n) + s }
        let e = n - 1
        let es = (e >= 0 ? "+" : "-") + String(abs(e))
        return k == 1 ? s + "e" + es : String(digits[0]) + "." + String(digits[1...]) + "e" + es
    }
}

/// SHA-256 thuần Swift, chỉ dùng khi không có CryptoKit (Linux, để chạy kiểm thử). Trên iOS dùng CryptoKit.
enum SHA256Fallback {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01,
        0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc,
        0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da, 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
        0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070, 0x19a4c116, 0x1e376c08,
        0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
        0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hash(_ message: [UInt8]) -> [UInt8] {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var m = message
        let bitLen = UInt64(message.count) * 8
        m.append(0x80)
        while m.count % 64 != 56 { m.append(0) }
        for i in (0..<8).reversed() { m.append(UInt8(truncatingIfNeeded: bitLen >> (UInt64(i) * 8))) }
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        var w = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: m.count, by: 64) {
            for i in 0..<16 {
                let b = chunk + i * 4
                w[i] = UInt32(m[b]) << 24 | UInt32(m[b + 1]) << 16 | UInt32(m[b + 2]) << 8 | UInt32(m[b + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var (a, b, c, d, e, f, g, hh) = (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7])
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                (hh, g, f, e, d, c, b, a) = (g, f, e, d &+ t1, c, b, a, t1 &+ t2)
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.flatMap { v in (0..<4).map { UInt8(truncatingIfNeeded: v >> (24 - UInt32($0) * 8)) } }
    }
}
