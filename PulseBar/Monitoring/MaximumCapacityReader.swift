import Foundation

/// The battery's "Maximum Capacity" exactly as System Settings shows it.
///
/// Apple filters this figure and lets no public API read it. Working it out from
/// the battery's raw capacity gives a number that drifts by a point or two from
/// day to day, so ask `system_profiler`, which reports Apple's own.
final class MaximumCapacityReader: @unchecked Sendable {
    static let shared = MaximumCapacityReader()

    enum Answer: Equatable {
        /// Not read yet; takes a moment after launch.
        case pending
        /// This Mac doesn't report it.
        case unavailable
        case percent(Int)
    }

    /// It changes over weeks.
    private static let refreshInterval: TimeInterval = 60 * 60

    private let lock = NSLock()
    private var answer: Answer = .pending
    private var lastRequest: TimeInterval?

    /// Returns what is known now, and refreshes in the background when that is old.
    func current() -> Answer {
        lock.lock()
        defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        if lastRequest.map({ now - $0 >= Self.refreshInterval }) ?? true {
            lastRequest = now
            DispatchQueue.global(qos: .utility).async { self.refresh() }
        }
        return answer
    }

    private func refresh() {
        let percent = Self.parse(Self.readPowerReport())
        lock.lock()
        defer { lock.unlock() }
        if let percent {
            answer = .percent(percent)
        } else if answer == .pending {
            answer = .unavailable
        }
    }

    private static func readPowerReport() -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return Data() }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data
    }

    static func parse(_ report: Data) -> Int? {
        guard let root = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
              let sections = root["SPPowerDataType"] as? [[String: Any]] else { return nil }
        for section in sections {
            guard let health = section["sppower_battery_health_info"] as? [String: Any],
                  let text = health["sppower_battery_health_maximum_capacity"] as? String,
                  let percent = Int(text.filter(\.isNumber)), (1...100).contains(percent) else { continue }
            return percent
        }
        return nil
    }
}
