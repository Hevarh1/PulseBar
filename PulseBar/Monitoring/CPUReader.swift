import Foundation
import Darwin

public final class CPUReader: @unchecked Sendable {
    typealias Ticks = (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)

    /// Ticks advance only ~100 times a second per core, so a shorter gap than
    /// this measures noise. Such calls get the previous sample again.
    private static let minimumInterval: TimeInterval = 0.1

    private let lock = NSLock()
    private var previous: (ticks: Ticks, uptime: TimeInterval)?
    private var lastSample: CPUSample?

    /// True after at least one host_statistics sample (delta baselines exist).
    var hasSamplingBaseline: Bool { previous != nil }
    public let chipModel: String
    public let coreCount: Int

    public init() {
        self.chipModel = CPUReader.readChipModel()
        self.coreCount = ProcessInfo.processInfo.processorCount
    }

    public func sample() -> CPUSample {
        lock.lock()
        defer { lock.unlock() }

        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        var cpuLoadInfo = host_cpu_load_info()

        let result = withUnsafeMutablePointer(to: &cpuLoadInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            return CPUSample(chipModel: chipModel, coreCount: coreCount)
        }

        return record(cpuLoadInfo.cpu_ticks, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Turns a tick count into a sample. Keeps the last sample when the counters
    /// haven't moved: macOS sometimes answers with cached counts.
    func record(_ ticks: Ticks, at uptime: TimeInterval) -> CPUSample {
        let unchanged = lastSample ?? CPUSample(chipModel: chipModel, coreCount: coreCount)
        guard let previous else {
            self.previous = (ticks, uptime)
            return unchanged
        }
        guard uptime - previous.uptime >= Self.minimumInterval,
              let usage = Self.usage(from: previous.ticks, to: ticks) else {
            return unchanged
        }
        self.previous = (ticks, uptime)

        let sample = CPUSample(
            userPercentage: usage.user,
            systemPercentage: usage.system,
            idlePercentage: usage.idle,
            totalPercentage: min(100.0, usage.user + usage.system),
            chipModel: chipModel,
            coreCount: coreCount,
            timestamp: Date()
        )
        lastSample = sample
        return sample
    }

    /// Percentages between two tick counts, or nil when no ticks passed.
    ///
    /// The kernel sums ticks over all cores in 32 bits, so the counters wrap
    /// after weeks of uptime (about 50 days with 10 cores). `&-` gives the
    /// right difference across a wrap, where `-` would crash.
    static func usage(from old: Ticks, to new: Ticks) -> (user: Double, system: Double, idle: Double)? {
        let user = Double(new.user &- old.user) + Double(new.nice &- old.nice)
        let system = Double(new.system &- old.system)
        let idle = Double(new.idle &- old.idle)
        let total = user + system + idle
        guard total > 0 else { return nil }
        return (user / total * 100, system / total * 100, idle / total * 100)
    }

    private static func readChipModel() -> String {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        if size > 0 {
            var brand = [CChar](repeating: 0, count: Int(size))
            sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0)
            let brandStr = String(cString: brand).trimmingCharacters(in: .whitespacesAndNewlines)
            if !brandStr.isEmpty {
                return brandStr
            }
        }
        return "Apple Silicon"
    }
}
