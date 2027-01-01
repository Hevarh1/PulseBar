import AppKit

public enum ProcessSort: String, CaseIterable, Identifiable, Sendable {
    case cpu = "CPU"
    case memory = "Memory"
    case disk = "Disk"

    public var id: String { rawValue }

    /// The heaviest users first, without those using nothing worth showing.
    /// Nil while there is nothing to compare yet.
    func top(_ count: Int, of usages: [ProcessUsage]) -> [ProcessUsage]? {
        let measured = usages.filter { value(of: $0) != nil }
        guard !measured.isEmpty else { return nil }
        return Array(heaviestFirst(measured.filter { (value(of: $0) ?? 0) >= minimum }).prefix(count))
    }

    /// Ties go by name, then ID, so idle rows don't swap places on every update.
    func heaviestFirst(_ usages: [ProcessUsage]) -> [ProcessUsage] {
        usages.sorted {
            let (a, b) = (value(of: $0) ?? 0, value(of: $1) ?? 0)
            return a == b ? ($0.name, $0.id) < ($1.name, $1.id) : a > b
        }
    }

    func value(of usage: ProcessUsage) -> Double? {
        switch self {
        case .cpu: return usage.cpuPercent
        case .memory: return Double(usage.memoryBytes)
        case .disk: return usage.diskBytesPerSec
        }
    }

    /// The given rows in the given order with their latest figures, without those that are gone.
    static func held(_ ids: [String], from usages: [ProcessUsage]) -> [ProcessUsage] {
        ids.compactMap { id in usages.first { $0.id == id } }
    }

    private var minimum: Double {
        switch self {
        case .cpu: return 0.05
        case .memory: return 1024 * 1024
        case .disk: return 1024
        }
    }
}

/// Feeds the dashboard's process list. Reads only while the list is on screen.
@MainActor
final class ProcessMonitor: ObservableObject {
    @Published private(set) var usages: [ProcessUsage] = []
    /// IDs of the apps that were asked to quit and haven't yet.
    @Published private(set) var quitting: Set<String> = []
    var sort: ProcessSort = .cpu

    private var quittable: [String: [NSRunningApplication]] = [:]
    private var isOnScreen = false

    /// Runs until the calling task is cancelled, which SwiftUI does when the list goes away.
    func run() async {
        isOnScreen = true
        defer { isOnScreen = false }
        let reader = ProcessReader()
        var isFirst = true
        while !Task.isCancelled {
            let refreshingMemory = sort == .memory
            let latest = await Task.detached(priority: .userInitiated) {
                reader.sample(refreshingMemory: refreshingMemory)
            }.value
            guard !Task.isCancelled else { return }
            quittable = Self.quittableApps(in: latest)
            usages = latest
            // CPU and disk need a second reading, so take that one sooner.
            try? await Task.sleep(for: .seconds(isFirst ? 1 : 2))
            isFirst = false
        }
    }

    // MARK: - Quitting

    func canQuit(_ usage: ProcessUsage) -> Bool {
        quittable[usage.id] != nil
    }

    /// Asks the app to quit the way its own Quit menu item does, so it can still offer to save.
    func quit(_ usage: ProcessUsage) {
        guard let apps = quittable[usage.id], quitting.insert(usage.id).inserted else { return }
        // False also when it quit in the meantime.
        guard apps.allSatisfy({ $0.terminate() || $0.isTerminated }) else {
            quitting.remove(usage.id)
            UtilityFeedback.showInfo(title: "Couldn’t Quit \(usage.name)", message: "macOS didn’t pass on the request. Try quitting it from the app itself.")
            return
        }
        Task {
            for _ in 0..<30 where !apps.allSatisfy(\.isTerminated) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            quitting.remove(usage.id)
            if apps.allSatisfy(\.isTerminated) {
                usages.removeAll { $0.id == usage.id }
            } else if isOnScreen {
                // Most likely it's asking about unsaved work, maybe behind other windows.
                apps.first { !$0.isTerminated }?.activate()
            }
        }
    }

    private static func quittableApps(in usages: [ProcessUsage]) -> [String: [NSRunningApplication]] {
        var running: [String: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            running[String(app.processIdentifier)] = app
        }
        var result: [String: [NSRunningApplication]] = [:]
        for usage in usages where usage.appPath != nil {
            let apps = usage.processes.compactMap { running[$0.id] }.filter {
                $0.activationPolicy != .prohibited
                    && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
                    && isQuittable(bundlePath: $0.bundleURL?.path ?? "")
            }
            if !apps.isEmpty { result[usage.id] = apps }
        }
        return result
    }

    /// Leaves out helpers inside another app, and the parts of macOS that are
    /// apps too (Finder, Dock, Control Center).
    nonisolated static func isQuittable(bundlePath: String) -> Bool {
        bundlePath.hasSuffix(".app")
            && !bundlePath.contains(".app/")
            && !bundlePath.hasPrefix("/System/Library/")
            && !bundlePath.hasPrefix("/Library/Apple/")
    }
}
