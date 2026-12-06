import XCTest
@testable import LeNhipCore

final class BriefTests: XCTestCase {
    private func days(sleepToday: Bool, stepsYesterday: Int64?) throws -> HealthDays {
        let records: [SleepRecord] = sleepToday
            ? [.ios(id: "a", source: "watch", value: "asleepCore", start: "2026-11-10T16:00:00.000Z", end: "2026-11-10T23:30:00.000Z")] : []
        return try Sleep.computeHealthDays(SleepInput(
            analysisZone: "Asia/Ho_Chi_Minh", now: "2026-11-11T01:00:00.000Z", selectedSource: nil, sourceRevision: 0, records: records,
            steps: [StepsDay(localDate: "2026-11-10", count: stepsYesterday, provenance: "PLATFORM_AGGREGATE")]))
    }

    func testData() throws {
        let b = Brief.health(availability: .AVAILABLE, sleepAccess: .ENABLED, stepsAccess: .ENABLED, days: try days(sleepToday: true, stepsYesterday: 6012))
        XCTAssertEqual(b.sleep, BriefLine(state: .DATA, value: 27000))
        XCTAssertEqual(b.steps, BriefLine(state: .DATA, value: 6012))
        XCTAssertEqual(b.today, "2026-11-11")
        XCTAssertTrue(b.sourceNeedsConfirmation)
    }

    func testZeroStepsIsDataNullIsMissing() throws {
        XCTAssertEqual(Brief.health(availability: .AVAILABLE, sleepAccess: .ENABLED, stepsAccess: .ENABLED, days: try days(sleepToday: false, stepsYesterday: 0)).steps,
                       BriefLine(state: .DATA, value: 0))
        let b = Brief.health(availability: .AVAILABLE, sleepAccess: .ENABLED, stepsAccess: .ENABLED, days: try days(sleepToday: false, stepsYesterday: nil))
        XCTAssertEqual(b.steps.state, .MISSING)
        XCTAssertEqual(b.sleep.state, .MISSING)
    }

    func testOffRevokedUnavailable() throws {
        let d = try days(sleepToday: true, stepsYesterday: 10)
        let b = Brief.health(availability: .AVAILABLE, sleepAccess: .NOT_ENABLED, stepsAccess: .REVOKED, days: d)
        XCTAssertEqual(b.sleep.state, .OFF)
        XCTAssertEqual(b.steps.state, .REVOKED)
        XCTAssertFalse(b.sourceNeedsConfirmation)
        XCTAssertEqual(Brief.health(availability: .OS_UNSUPPORTED, sleepAccess: .ENABLED, stepsAccess: .ENABLED, days: d).sleep.state, .UNAVAILABLE)
        XCTAssertEqual(Brief.health(availability: .AVAILABLE, sleepAccess: .ENABLED, stepsAccess: .ENABLED, days: nil).steps.state, .UNAVAILABLE)
    }

    func testRevisionCounter() {
        var c = RevisionCounter()
        let r: [SleepRecord] = [.ios(id: "a", source: "w", value: "asleepCore", start: "2026-11-10T16:00:00Z", end: "2026-11-10T23:00:00Z")]
        XCTAssertEqual(c.next(records: r, steps: [], selectedSource: nil), 0)
        XCTAssertEqual(c.next(records: r, steps: [], selectedSource: nil), 0)
        XCTAssertEqual(c.next(records: [], steps: [], selectedSource: nil), 1)
        XCTAssertEqual(c.next(records: [], steps: [], selectedSource: "w"), 2)
    }
}
