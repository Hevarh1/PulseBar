import XCTest
@testable import PulseBar

final class CounterTests: XCTestCase {
    func testCPUUsageSurvivesCounterWrap() throws {
        let usage = try XCTUnwrap(CPUReader.usage(
            from: (user: 100, system: 100, idle: UInt32.max - 29, nice: 0),
            to: (user: 120, system: 110, idle: 40, nice: 0)
        ))
        XCTAssertEqual(usage.user, 20, accuracy: 0.001)
        XCTAssertEqual(usage.system, 10, accuracy: 0.001)
        XCTAssertEqual(usage.idle, 70, accuracy: 0.001)
    }

    func testCPUUsageNeedsElapsedTicks() {
        XCTAssertNil(CPUReader.usage(from: (1, 2, 3, 4), to: (1, 2, 3, 4)))
    }

    func testCPUSampleIsKeptWhenThereIsNothingNewToMeasure() {
        let reader = CPUReader()
        _ = reader.record((0, 0, 0, 0), at: 100)
        XCTAssertEqual(reader.record((20, 10, 70, 0), at: 101).totalPercentage, 30, accuracy: 0.001)
        XCTAssertEqual(reader.record((21, 10, 70, 0), at: 101.004).totalPercentage, 30, accuracy: 0.001, "too soon")
        XCTAssertEqual(reader.record((20, 10, 70, 0), at: 102).totalPercentage, 30, accuracy: 0.001, "cached counters")
        XCTAssertEqual(reader.record((70, 20, 110, 0), at: 103).totalPercentage, 60, accuracy: 0.001)
    }

    func testReconnectedInterfaceIsNotNewTraffic() {
        let moved = NetworkReader.bytesMoved(
            from: ["en0": .init(inBytes: 1_000, outBytes: 500)],
            to: [
                "en0": .init(inBytes: 1_200, outBytes: 550),
                "utun4": .init(inBytes: 3_000_000_000, outBytes: 2_000_000_000)
            ]
        )
        XCTAssertEqual(moved.inBytes, 200)
        XCTAssertEqual(moved.outBytes, 50)
    }

    func testNetworkCounterWrapAndReset() {
        let moved = NetworkReader.bytesMoved(
            from: ["en0": .init(inBytes: UInt32.max - 99, outBytes: 5_000)],
            to: ["en0": .init(inBytes: 100, outBytes: 10)]
        )
        XCTAssertEqual(moved.inBytes, 200, "wrapped at 4 GB")
        XCTAssertEqual(moved.outBytes, 0, "reset, not wrapped")
    }
}

final class SpecialKeyEventTests: XCTestCase {
    func testBlocksMediaKeysButNotMouseButtons() {
        XCTAssertTrue(SpecialKeyEvent.matches(type: 14, subtype: 8))
        XCTAssertFalse(SpecialKeyEvent.matches(type: 14, subtype: 7))
        XCTAssertFalse(SpecialKeyEvent.matches(type: 14, subtype: nil))
        XCTAssertFalse(SpecialKeyEvent.matches(type: 10, subtype: 8))
    }

    func testRealMediaKeyEventIsRecognised() throws {
        let event = try XCTUnwrap(NSEvent.otherEvent(
            with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: 0, context: nil, subtype: 8, data1: 0, data2: -1
        )?.cgEvent)
        XCTAssertTrue(SpecialKeyEvent.matches(
            type: event.type.rawValue,
            subtype: NSEvent(cgEvent: event)?.subtype.rawValue
        ))
    }
}

@MainActor
final class MenuBarWidthTests: XCTestCase {
    func testLongestValuesFitTheirColumns() {
        let mb = 1024.0 * 1024
        let rates: [Double] = [1023, 1023 * 1024, 88.8 * mb, 99.96 * mb, 999 * mb, 1000 * mb, 88.8 * 1024 * mb]
        // 59m, 23h 59m, 88d 23h, 200d 23h
        let uptimes: [TimeInterval] = [3_540, 86_340, 7_686_000, 17_362_800]
        let values: [MenuBarMetricKind: [String]] = [
            .temperature: ["100°", "212°"],
            .memory: ["100%"],
            .cpu: ["100%"],
            .battery: ["100%"],
            .network: rates.map(MenuBarRenderer.formatNetworkRate),
            .uptime: uptimes.map(MenuBarRenderer.formatUptime)
        ]
        for kind in MenuBarMetricKind.allCases {
            for value in values[kind] ?? [] {
                let width = (value as NSString).size(withAttributes: [.font: MenuBarRenderer.valueFont]).width
                XCTAssertLessThanOrEqual(width, MenuBarRenderer.itemWidth(for: kind), "\(kind) \(value)")
            }
        }
    }
}

@MainActor
final class SamplingTests: XCTestCase {
    /// Opening used to sample twice within milliseconds.
    func testOpeningTheDashboardTakesOneSample() async throws {
        let coordinator = MetricsCoordinator.shared
        let interval = AppSettings.shared.samplingInterval
        AppSettings.shared.samplingInterval = 5
        defer {
            coordinator.setDashboardVisible(false)
            AppSettings.shared.samplingInterval = interval
        }
        try await Task.sleep(for: .seconds(1.5))
        coordinator.stopSampling()
        try await Task.sleep(for: .milliseconds(100))
        let before = coordinator.sampleTick
        coordinator.setDashboardVisible(true)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(coordinator.sampleTick - before, 1)
    }
}

@MainActor
final class AppUpdaterTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("PulseBar tests' \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try? FileManager.default.removeItem(at: folder)
    }

    func testCheckIsDueAfterSixHoursOrWithoutASuccessfulCheck() {
        let now = Date()
        XCTAssertTrue(AppUpdater.isCheckDue(last: nil, now: now))
        XCTAssertFalse(AppUpdater.isCheckDue(last: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(AppUpdater.isCheckDue(last: now.addingTimeInterval(-6 * 3600), now: now))
        XCTAssertTrue(AppUpdater.isCheckDue(last: now.addingTimeInterval(3600), now: now))
    }

    func testLaterHoldsThePromptForADay() {
        let now = Date()
        func prompts(_ version: String, skipped: String? = nil, hoursAgo: Double) -> Bool {
            AppUpdater.shouldPrompt(
                version: version,
                skipped: skipped,
                lastPrompt: ("2.0.0", now.addingTimeInterval(-hoursAgo * 3600)),
                now: now
            )
        }
        XCTAssertFalse(prompts("2.0.0", hoursAgo: 6))
        XCTAssertTrue(prompts("2.0.0", hoursAgo: 24))
        XCTAssertTrue(prompts("2.1.0", hoursAgo: 1))
        XCTAssertFalse(prompts("2.1.0", skipped: "2.1.0", hoursAgo: 48))
    }

    func testReplacementInstallsTheNewApp() throws {
        let source = try makeApp("download/PulseBar.app", contents: "new")
        let destination = try makeApp("Applications/PulseBar.app", contents: "old")
        XCTAssertEqual(try runReplacement(source, destination), destination.path)
        XCTAssertEqual(try contents(of: destination), "new")
        XCTAssertEqual(try siblings(of: destination), ["PulseBar.app"])
    }

    func testFailedCopyKeepsAndReopensTheOldApp() throws {
        let destination = try makeApp("Applications/PulseBar.app", contents: "old")
        let missing = folder.appendingPathComponent("missing.app")
        XCTAssertEqual(try runReplacement(missing, destination), destination.path)
        XCTAssertEqual(try contents(of: destination), "old")
        XCTAssertEqual(try siblings(of: destination), ["PulseBar.app"])
    }

    func testReadOnlyFolderCannotBeReplaced() throws {
        let app = try makeApp("PulseBar.app", contents: "old")
        XCTAssertTrue(AppUpdater.canReplace(appAt: app))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        XCTAssertFalse(AppUpdater.canReplace(appAt: app))
        XCTAssertFalse(AppUpdater.canReplace(appAt: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/d/PulseBar.app")))
    }

    func testArchitectureCheck() throws {
        XCTAssertTrue(AppUpdater.runsOnThisMac(appAt: URL(fileURLWithPath: "/System/Applications/Calculator.app")))
        XCTAssertFalse(AppUpdater.runsOnThisMac(appAt: try makeApp("Broken.app", contents: "not a program")))
    }

    // MARK: - Helpers

    private func makeApp(_ path: String, contents: String) throws -> URL {
        let app = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try contents.write(to: app.appendingPathComponent("version"), atomically: true, encoding: .utf8)
        return app
    }

    private func contents(of app: URL) throws -> String {
        try String(contentsOf: app.appendingPathComponent("version"), encoding: .utf8)
    }

    private func siblings(of app: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: app.deletingLastPathComponent().path)
    }

    /// Runs the real script with `echo` in place of `open`; returns what it would open.
    private func runReplacement(_ source: URL, _ destination: URL) throws -> String {
        let finished = Process()
        finished.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try finished.run()
        finished.waitUntilExit()

        let script = folder.appendingPathComponent("swap.sh")
        try AppUpdater.replacementScript(
            pid: finished.processIdentifier, source: source, destination: destination, openCommand: "/bin/echo"
        ).write(to: script, atomically: true, encoding: .utf8)
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
    }
}
