import XCTest
@testable import PulseBar

final class ProcessTests: XCTestCase {
    private typealias Raw = ProcessReader.Raw

    func testParsesPS() {
        let parsed = ProcessReader.parsePS("""
          406 157:58.12 821248 WindowServer
           81   1:02:03.50   2048 Code Helper (Renderer)
        garbage
        """)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[406]?.cpuSeconds ?? 0, 9478.12, accuracy: 0.001)
        XCTAssertEqual(parsed[406]?.memoryBytes, 821248 * 1024)
        XCTAssertEqual(parsed[81]?.cpuSeconds ?? 0, 3723.5, accuracy: 0.001)
        XCTAssertEqual(parsed[81]?.name, "Code Helper (Renderer)")
    }

    func testParsesTop() {
        let parsed = ProcessReader.parseTop("""
        Processes: 817 total, 3 running
        PID    MEM
        406    802M+
        81     3G
        7      1536K-
        """)
        XCTAssertEqual(parsed, [406: 802 << 20, 81: 3 << 30, 7: 1536 << 10])
    }

    func testHelpersBelongToTheOutermostApp() {
        let helper = ProcessReader.identity(
            path: "/Applications/Code.app/Contents/Frameworks/Code Helper.app/Contents/MacOS/Code Helper",
            fallbackName: ""
        )
        XCTAssertEqual(helper.name, "Code")
        XCTAssertEqual(helper.appPath, "/Applications/Code.app")
        let tool = ProcessReader.identity(path: "/usr/libexec/trustd", fallbackName: "")
        XCTAssertEqual(tool.name, "trustd")
        XCTAssertNil(tool.appPath)
        XCTAssertEqual(ProcessReader.identity(path: "", fallbackName: "ghost").name, "ghost")
    }

    func testGroupsAndRates() throws {
        let app = ProcessReader.Identity(id: "A", name: "A", appPath: "A")
        let daemon = ProcessReader.Identity(id: "d", name: "d", appPath: nil)
        let groups = ProcessReader.group(
            [
                1: Raw(cpuSeconds: 12, memoryBytes: 100, diskBytes: 5_000, name: "Helper"),
                2: Raw(cpuSeconds: 2, memoryBytes: 50, diskBytes: 1_000, name: "Helper"), // started since
                3: Raw(cpuSeconds: 7, memoryBytes: 10, diskBytes: nil)
            ],
            previous: [
                1: Raw(cpuSeconds: 10, memoryBytes: 90, diskBytes: 3_000),
                3: Raw(cpuSeconds: 7, memoryBytes: 10, diskBytes: nil)
            ],
            elapsed: 2, coreCount: 4, identities: [1: app, 2: app, 3: daemon]
        )
        let a = try XCTUnwrap(groups.first { $0.id == "A" })
        XCTAssertEqual(ProcessSort.cpu.heaviestFirst(a.processes).map(\.id), ["1", "2"], "tied, so by ID")
        XCTAssertEqual(a.processes.reduce(0) { $0 + $1.memoryBytes }, a.memoryBytes)
        XCTAssertEqual(ProcessSort.memory.heaviestFirst(a.processes).first?.name, "Helper")
        XCTAssertEqual(a.memoryBytes, 150)
        XCTAssertEqual(a.cpuPercent ?? 0, 50, accuracy: 0.001)
        XCTAssertEqual(a.diskBytesPerSec ?? 0, 1_500, accuracy: 0.001)
        let d = try XCTUnwrap(groups.first { $0.id == "d" })
        XCTAssertEqual(d.cpuPercent, 0)
        XCTAssertNil(d.diskBytesPerSec)

        XCTAssertEqual(ProcessSort.cpu.top(5, of: groups)?.map(\.id), ["A"], "idle ones are left out")
        XCTAssertEqual(ProcessSort.cpu.top(5, of: [ProcessUsage(id: "x", name: "x", appPath: nil)]), nil, "not measured yet")
    }

    func testOnlyRealAppsCanBeQuit() {
        XCTAssertTrue(ProcessMonitor.isQuittable(bundlePath: "/Applications/Code.app"))
        XCTAssertTrue(ProcessMonitor.isQuittable(bundlePath: "/System/Applications/Music.app"))
        XCTAssertFalse(ProcessMonitor.isQuittable(bundlePath: "/System/Library/CoreServices/Finder.app"))
        XCTAssertFalse(ProcessMonitor.isQuittable(bundlePath: "/Library/Apple/System/Library/PrivateFrameworks/X.framework/Updater.app"))
        XCTAssertFalse(ProcessMonitor.isQuittable(bundlePath: "/Applications/Code.app/Contents/Frameworks/Code Helper.app"))
        XCTAssertFalse(ProcessMonitor.isQuittable(bundlePath: ""))
    }

    func testHeldRowsKeepTheirOrder() {
        let usages = ["a", "b", "c"].map { ProcessUsage(id: $0, name: $0, appPath: nil) }
        XCTAssertEqual(ProcessSort.held(["c", "gone", "a"], from: usages).map(\.id), ["c", "a"])
    }

    /// A busy thread for about a second must show up as roughly one core.
    func testMeasuresThisProcess() throws {
        let reader = ProcessReader()
        let first = reader.sample()
        XCTAssertTrue(first.allSatisfy { $0.cpuPercent == nil })
        let end = Date().addingTimeInterval(1)
        while Date() < end {}
        // Under Xcode's own test runner this process counts as part of Xcode.
        let path = try XCTUnwrap(Bundle.main.executablePath)
        let id = ProcessReader.identity(path: path, fallbackName: "").id
        let me = try XCTUnwrap(reader.sample().first { $0.id == id })
        let cores = (me.cpuPercent ?? 0) / 100 * Double(ProcessInfo.processInfo.activeProcessorCount)
        XCTAssertGreaterThan(cores, 0.5)
        XCTAssertGreaterThan(me.memoryBytes, 1_000_000)
    }

    func testSeesOtherUsersProcesses() {
        XCTAssertTrue(ProcessReader().sample().contains { $0.name == "launchd" && $0.memoryBytes > 0 })
    }
}
