import Darwin
import Foundation

/// What one app (with all its helper processes), one program or one process is using.
public struct ProcessUsage: Identifiable, Sendable, Equatable {
    /// The app bundle or executable path (the process ID for a single process),
    /// so a row keeps its identity as it moves.
    public let id: String
    public let name: String
    /// Set for apps; other programs have no icon of their own.
    public let appPath: String?
    /// The single processes behind an app or program. Empty for a process itself.
    public var processes: [ProcessUsage] = []
    /// Share of the whole Mac's CPU (0–100), so rows add up to the CPU tile.
    /// Nil until there are two readings to compare.
    public var cpuPercent: Double?
    public var memoryBytes: UInt64 = 0
    /// Nil until there are two readings to compare.
    public var diskBytesPerSec: Double?
}

/// Lists what every process uses, grouped by app.
///
/// The kernel gives exact figures for the user's own processes. It refuses them
/// for processes of other users (WindowServer, root daemons), so those come from
/// two system tools that are allowed to read them: CPU time from `/bin/ps` and
/// memory from `/usr/bin/top`. Neither tells their disk activity.
final class ProcessReader: @unchecked Sendable {
    struct Raw: Equatable {
        var cpuSeconds: Double
        var memoryBytes: UInt64
        /// Nil when macOS doesn't tell.
        var diskBytes: UInt64?
        var name = ""
    }

    struct Identity: Equatable {
        let id: String
        let name: String
        let appPath: String?
    }

    private let lock = NSLock()
    private let coreCount = max(1, ProcessInfo.processInfo.activeProcessorCount)
    private var previous: (raw: [pid_t: Raw], uptime: TimeInterval)?
    /// Cached from a process's second reading on: a new one may still be about
    /// to replace itself with another program.
    private var identities: [pid_t: Identity] = [:]

    /// Memory of every process according to `top`, and when it was read.
    private var footprints: (bytes: [pid_t: UInt64], uptime: TimeInterval)?
    /// `top` takes about 0.2 s of CPU time, so don't ask it on every sample.
    private static let footprintInterval: TimeInterval = 10

    /// Takes about 30 ms, or 250 ms when `top` runs too. Call it off the main thread.
    /// - Parameter refreshingMemory: Keep the memory of system processes current.
    ///   It's read at least once either way.
    func sample(refreshingMemory: Bool = true) -> [ProcessUsage] {
        lock.lock()
        defer { lock.unlock() }

        let now = ProcessInfo.processInfo.systemUptime
        if footprints.map({ refreshingMemory && now - $0.uptime >= Self.footprintInterval }) ?? true {
            let output = Self.run("/usr/bin/top", ["-l", "1", "-stats", "pid,mem"])
            footprints = (Self.parseTop(output), now)
        }

        let raw = Self.readAll(footprints: footprints?.bytes ?? [:])
        let uptime = ProcessInfo.processInfo.systemUptime

        var current: [pid_t: Identity] = [:]
        var known: [pid_t: Identity] = [:]
        for (pid, usage) in raw {
            let identity = identities[pid] ?? Self.identity(of: pid, fallbackName: usage.name)
            current[pid] = identity
            if previous?.raw[pid] != nil { known[pid] = identity }
        }
        identities = known

        let result = Self.group(
            raw,
            previous: previous?.raw,
            elapsed: uptime - (previous?.uptime ?? uptime),
            coreCount: coreCount,
            identities: current
        )
        previous = (raw, uptime)
        return result
    }

    /// Adds processes up per app and turns counters into rates.
    static func group(
        _ raw: [pid_t: Raw],
        previous: [pid_t: Raw]?,
        elapsed: TimeInterval,
        coreCount: Int,
        identities: [pid_t: Identity]
    ) -> [ProcessUsage] {
        var groups: [String: ProcessUsage] = [:]
        for (pid, usage) in raw {
            guard let identity = identities[pid] else { continue }
            var group = groups[identity.id]
                ?? ProcessUsage(id: identity.id, name: identity.name, appPath: identity.appPath)
            var process = ProcessUsage(
                id: String(pid),
                name: usage.name.isEmpty ? identity.name : usage.name,
                appPath: nil
            )
            process.memoryBytes = usage.memoryBytes

            if let previous, elapsed > 0 {
                // A process that wasn't there before started since, so all it used counts.
                let old = previous[pid]
                let seconds = max(0, usage.cpuSeconds - (old?.cpuSeconds ?? 0))
                process.cpuPercent = seconds / elapsed / Double(coreCount) * 100
                if let bytes = usage.diskBytes {
                    let before = old.map { $0.diskBytes ?? bytes } ?? 0
                    process.diskBytesPerSec = Double(bytes > before ? bytes - before : 0) / elapsed
                }
            }

            group.memoryBytes += process.memoryBytes
            if let cpu = process.cpuPercent { group.cpuPercent = (group.cpuPercent ?? 0) + cpu }
            if let disk = process.diskBytesPerSec { group.diskBytesPerSec = (group.diskBytesPerSec ?? 0) + disk }
            group.processes.append(process)
            groups[identity.id] = group
        }
        return Array(groups.values)
    }

    // MARK: - Names

    private static func identity(of pid: pid_t, fallbackName: String) -> Identity {
        var path = executablePath(of: pid)
        // Web pages run in shared WebKit processes; count them for the app showing them.
        if path.contains("/com.apple.WebKit."), let owner = responsiblePID(for: pid), owner != pid {
            let ownerPath = executablePath(of: owner)
            if !ownerPath.isEmpty { path = ownerPath }
        }
        return identity(path: path, fallbackName: fallbackName)
    }

    /// Helpers live inside their app's bundle, so the outermost `.app` is the owner.
    static func identity(path: String, fallbackName: String) -> Identity {
        if let range = path.range(of: ".app/") {
            let app = String(path[..<range.lowerBound]) + ".app"
            let name = ((app as NSString).lastPathComponent as NSString).deletingPathExtension
            return Identity(id: app, name: name, appPath: app)
        }
        let name = path.isEmpty ? fallbackName : (path as NSString).lastPathComponent
        return Identity(id: path.isEmpty ? name : path, name: name, appPath: nil)
    }

    private static func executablePath(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : ""
    }

    private typealias ResponsiblePIDFunction = @convention(c) (pid_t) -> pid_t
    /// What Activity Monitor uses to say which app a process works for. Not in
    /// the public headers, so look it up and do without if it goes away.
    private static let responsiblePIDFunction: ResponsiblePIDFunction? = {
        let anyImage = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        return dlsym(anyImage, "responsibility_get_pid_responsible_for_pid")
            .map { unsafeBitCast($0, to: ResponsiblePIDFunction.self) }
    }()

    private static func responsiblePID(for pid: pid_t) -> pid_t? {
        responsiblePIDFunction.map { $0(pid) }.flatMap { $0 > 0 ? $0 : nil }
    }

    // MARK: - Reading

    private static func readAll(footprints: [pid_t: UInt64]) -> [pid_t: Raw] {
        var result = parsePS(run("/bin/ps", ["-Aceo", "pid=,time=,rss=,comm="]))
        // Resident memory from `ps` leaves out graphics and compressed memory:
        // for WindowServer that is most of it.
        for (pid, bytes) in footprints { result[pid]?.memoryBytes = bytes }
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        for pid in pids.prefix(max(0, Int(count))) where pid > 0 {
            guard var exact = exactUsage(of: pid) else { continue }
            exact.name = result[pid]?.name ?? ""
            result[pid] = exact
        }
        return result
    }

    private static let secondsPerTick: Double = {
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }()

    /// Nil for processes of other users.
    private static func exactUsage(of pid: pid_t) -> Raw? {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { return nil }
        return Raw(
            cpuSeconds: Double(info.ri_user_time &+ info.ri_system_time) * secondsPerTick,
            // The same figure Activity Monitor shows in its Memory column.
            memoryBytes: info.ri_phys_footprint,
            diskBytes: info.ri_diskio_bytesread &+ info.ri_diskio_byteswritten
        )
    }

    private static func run(_ tool: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.environment = ["LC_ALL": "C"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Lines like `406    802M`, after a header. A trailing + or - marks a change.
    static func parseTop(_ text: String) -> [pid_t: UInt64] {
        let units: [Character: Double] = ["B": 1, "K": 1024, "M": 1_048_576, "G": 1_073_741_824]
        var result: [pid_t: UInt64] = [:]
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count == 2, let pid = pid_t(fields[0]) else { continue }
            let size = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: "+-"))
            guard let unit = size.last.flatMap({ units[$0] }), let number = Double(size.dropLast()) else { continue }
            result[pid] = UInt64(number * unit)
        }
        return result
    }

    /// Lines like `  406 157:58.12 821248 WindowServer` (rss in KB).
    static func parsePS(_ text: String) -> [pid_t: Raw] {
        var result: [pid_t: Raw] = [:]
        for line in text.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard fields.count == 4, let pid = pid_t(fields[0]), let kilobytes = UInt64(fields[2]) else { continue }
            let seconds = fields[1].split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
            result[pid] = Raw(
                cpuSeconds: seconds,
                memoryBytes: kilobytes * 1024,
                diskBytes: nil,
                name: fields[3].trimmingCharacters(in: .whitespaces)
            )
        }
        return result
    }
}
