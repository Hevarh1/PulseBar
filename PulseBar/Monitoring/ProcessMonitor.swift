import Foundation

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
    var sort: ProcessSort = .cpu

    /// Runs until the calling task is cancelled, which SwiftUI does when the list goes away.
    func run() async {
        let reader = ProcessReader()
        var isFirst = true
        while !Task.isCancelled {
            let refreshingMemory = sort == .memory
            let latest = await Task.detached(priority: .userInitiated) {
                reader.sample(refreshingMemory: refreshingMemory)
            }.value
            guard !Task.isCancelled else { return }
            usages = latest
            // CPU and disk need a second reading, so take that one sooner.
            try? await Task.sleep(for: .seconds(isFirst ? 1 : 2))
            isFirst = false
        }
    }
}
