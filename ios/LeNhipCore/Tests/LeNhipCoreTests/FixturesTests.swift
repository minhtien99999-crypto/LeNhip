import Foundation
import XCTest
@testable import LeNhipCore

/// LNH-D01 (phần chạy được không cần máy thật): fixture LNH-SLEEP-1 S01–S16 và vector JCS dùng chung với web và Android (T03, T14).
final class FixturesTests: XCTestCase {
    /// contracts/ ở gốc repo; có thể đặt LENHIP_CONTRACTS khi chạy ở chỗ khác.
    private var contracts: URL {
        if let p = ProcessInfo.processInfo.environment["LENHIP_CONTRACTS"] { return URL(fileURLWithPath: p) }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../contracts").standardized
    }

    private func read(_ url: URL) throws -> Json { try Json.parse(String(decoding: try Data(contentsOf: url), as: UTF8.self)) }

    func testSleepFixtures() throws {
        let dir = contracts.appendingPathComponent("fixtures/sleep")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".json") }.sorted()
        XCTAssertEqual(files, (1...16).map { String(format: "S%02d.json", $0) })
        var cases = 0
        for f in files {
            let doc = try read(dir.appendingPathComponent(f))
            XCTAssertEqual(doc["algorithm_version"]?.stringValue, SleepAlgorithm.version)
            for (i, c) in (doc["cases"]?.arrayValue ?? []).enumerated() {
                let out = try Sleep.computeHealthDays(Sleep.input(fromJson: c["input"]!)).toJson()
                let expected = c["expected"]!
                if out != expected {
                    XCTFail("\(f) ca \(i) khác fixture:\n  có:  \(try Jcs.canonicalize(out))\n  cần: \(try Jcs.canonicalize(expected))")
                }
                cases += 1
            }
        }
        XCTAssertGreaterThanOrEqual(cases, 16)
    }

    func testJcsVectors() throws {
        let doc = try read(contracts.appendingPathComponent("fixtures/jcs-vectors.json"))
        for v in doc["vectors"]?.arrayValue ?? [] {
            let name = v["name"]?.stringValue ?? "?"
            let input = try Json.parse(v["input_json"]!.stringValue!)
            XCTAssertEqual(try Jcs.canonicalize(input), v["canonical"]?.stringValue, "\(name): dạng chuẩn")
            XCTAssertEqual(try Jcs.digest(input), v["sha256_b64url"]?.stringValue, "\(name): digest")
        }
    }

    func testJcsNumbers() throws {
        let cases: [(Double, String)] = [
            (0.1, "0.1"), (1e21, "1e+21"), (1e20, "100000000000000000000"), (1.5e-7, "1.5e-7"), (123.456, "123.456"),
            (-0.0, "0"), (Double.leastNonzeroMagnitude, "5e-324"), (Double.greatestFiniteMagnitude, "1.7976931348623157e+308"), (0.3 - 0.1, "0.19999999999999998"),
        ]
        for (d, s) in cases { XCTAssertEqual(try Jcs.number(d), s, "số \(d)") }
        XCTAssertThrowsError(try Jcs.number(.nan))
        XCTAssertThrowsError(try Json.parse("\"\\uD800\""))
        XCTAssertEqual(Jcs.base64url(Jcs.sha256(Array("abc".utf8))), "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0")
    }

    func testRejectsBadInput() throws {
        let ok = SleepInput(analysisZone: "Asia/Ho_Chi_Minh", now: "2026-11-11T03:00:00Z", selectedSource: nil, sourceRevision: 0, records: [])
        XCTAssertNoThrow(try Sleep.computeHealthDays(ok))
        var bad = ok; bad.analysisZone = "Mars/Base"
        XCTAssertThrowsError(try Sleep.computeHealthDays(bad))
        bad = ok; bad.analysisZone = "../etc"
        XCTAssertThrowsError(try Sleep.computeHealthDays(bad))
        bad = ok; bad.now = "2026-11-11 03:00"
        XCTAssertThrowsError(try Sleep.computeHealthDays(bad))
        bad = ok; bad.sourceRevision = -1
        XCTAssertThrowsError(try Sleep.computeHealthDays(bad))
    }
}
