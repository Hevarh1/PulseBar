import XCTest
@testable import PulseBar

@MainActor
final class UsageReporterTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "UsageReporterTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeReporter(
        enabled: Bool = true,
        now: @escaping () -> Date,
        accept: Bool = true,
        sent: @escaping (UsageReporter.Ping) -> Void
    ) -> UsageReporter {
        UsageReporter(
            defaults: defaults,
            isEnabled: { enabled },
            now: now,
            send: { ping in sent(ping); return accept }
        )
    }

    private func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    func testFirstRunSendsInstallThenDaily() async {
        var events: [UsageReporter.Event] = []
        let reporter = makeReporter(now: { self.date("2026-12-01T10:00:00Z") }) { events.append($0.event) }

        await reporter.reportIfDue()

        XCTAssertEqual(events, [.install, .daily])
        XCTAssertTrue(defaults.bool(forKey: UsageReporter.installReportedKey))
        XCTAssertEqual(defaults.string(forKey: UsageReporter.lastDailyDayKey), "2026-12-01")
    }

    func testSendsDailyOnlyOncePerUTCDay() async {
        var clock = date("2026-12-01T00:30:00Z")
        var events: [UsageReporter.Event] = []
        let reporter = makeReporter(now: { clock }) { events.append($0.event) }

        await reporter.reportIfDue()
        clock = date("2026-12-01T23:59:00Z")
        await reporter.reportIfDue()
        XCTAssertEqual(events, [.install, .daily])

        clock = date("2026-12-02T00:01:00Z")
        await reporter.reportIfDue()
        XCTAssertEqual(events, [.install, .daily, .daily])
    }

    func testFailedSendIsRetriedLater() async {
        var events: [UsageReporter.Event] = []
        let offline = makeReporter(now: { self.date("2026-12-01T10:00:00Z") }, accept: false) { events.append($0.event) }

        await offline.reportIfDue()
        XCTAssertEqual(events, [.install], "stops after the first failure")
        XCTAssertFalse(defaults.bool(forKey: UsageReporter.installReportedKey))
        XCTAssertNil(defaults.string(forKey: UsageReporter.lastDailyDayKey))

        let online = makeReporter(now: { self.date("2026-12-01T11:00:00Z") }) { events.append($0.event) }
        await online.reportIfDue()
        XCTAssertEqual(events, [.install, .install, .daily])
    }

    func testDisabledSendsNothing() async {
        var events: [UsageReporter.Event] = []
        let reporter = makeReporter(enabled: false, now: Date.init) { events.append($0.event) }

        await reporter.reportIfDue()

        XCTAssertTrue(events.isEmpty)
    }

    func testPingCarriesOnlyCoarseFields() throws {
        let ping = UsageReporter.Ping(event: .daily, version: "1.6.0", os: "15", arch: "arm64")
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ping)) as? [String: String]

        XCTAssertEqual(json, ["event": "daily", "version": "1.6.0", "os": "15", "arch": "arm64"])
        XCTAssertTrue(UsageReporter.osMajor.allSatisfy(\.isNumber))
    }

    func testUTCDayIgnoresLocalTimeZone() {
        // 23:30 on Nov 30 in UTC-8 is already Dec 1 in UTC.
        XCTAssertEqual(UsageReporter.utcDay(date("2026-12-01T07:30:00Z")), "2026-12-01")
        XCTAssertEqual(UsageReporter.utcDay(date("2026-11-30T23:59:59Z")), "2026-11-30")
    }
}
