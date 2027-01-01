import AppKit

public enum MenuBarMetricKind: String, CaseIterable, Equatable {
    case temperature
    case memory
    case cpu
    case network
    case battery
    case uptime

    var shortLabel: String {
        switch self {
        case .temperature: return "TEM"
        case .memory: return "MEM"
        case .cpu: return "CPU"
        case .network: return "NET"
        case .battery: return "BAT"
        case .uptime: return "UP"
        }
    }

    /// Full name for VoiceOver.
    var spokenName: String {
        switch self {
        case .temperature: return "Temperature"
        case .memory: return "Memory"
        case .cpu: return "CPU"
        case .network: return "Network"
        case .battery: return "Battery"
        case .uptime: return "Uptime"
        }
    }
}

@MainActor
public enum MenuBarRenderer {
    /// Not the full 13pt `menuBarFont`: that is sized for one-line menu titles
    /// and looks huge in a two-line column.
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)

    /// Column width, fixed per metric so the bar doesn't jiggle as digits change,
    /// and just wide enough for the metric's longest value.
    static func itemWidth(for kind: MenuBarMetricKind) -> CGFloat {
        switch kind {
        case .temperature: return 29
        case .memory, .cpu, .battery: return 33
        case .network: return 39
        case .uptime: return 52
        }
    }

    public static func enabledKinds(settings: AppSettings, snapshot: SystemSnapshot) -> [MenuBarMetricKind] {
        var kinds: [MenuBarMetricKind] = []
        if settings.showMenuBarTemperature { kinds.append(.temperature) }
        if settings.showMenuBarMemory { kinds.append(.memory) }
        if settings.showMenuBarCPU { kinds.append(.cpu) }
        if settings.showMenuBarNetwork { kinds.append(.network) }
        if settings.showMenuBarBattery && snapshot.battery.isPresent { kinds.append(.battery) }
        if settings.showMenuBarUptime { kinds.append(.uptime) }
        return kinds
    }

    /// The number behind the metrics that change all the time, in display units.
    static func reading(for kind: MenuBarMetricKind, snapshot: SystemSnapshot, settings: AppSettings) -> Double? {
        switch kind {
        case .temperature:
            return snapshot.thermal.temperatureCelsius.map {
                settings.temperatureUnit == .fahrenheit ? $0 * 9 / 5 + 32 : $0
            }
        case .memory: return snapshot.memory.usedPercentage
        case .cpu: return snapshot.cpu.totalPercentage
        case .network, .battery, .uptime: return nil
        }
    }

    /// Keeps the shown whole number until the reading clearly leaves it, so 61.5
    /// doesn't flip between 61 and 62. macOS spends about 16 ms re-snapshotting a
    /// menu bar item whenever its image changes, PulseBar's largest idle cost.
    static func steadied(_ reading: Double, shown: Double?) -> Double {
        if let shown, abs(reading - shown) < 0.8 { return shown }
        return reading.rounded()
    }

    public static func displayValue(for kind: MenuBarMetricKind, snapshot: SystemSnapshot, settings: AppSettings) -> String {
        switch kind {
        case .temperature:
            if let temp = snapshot.thermal.temperatureCelsius {
                // Menu bar: compact "74°" (unit letter omitted in the tiny cell).
                return Formatters.formatTemperatureMenuBar(temp, unit: settings.temperatureUnit)
            }
            return "—"
        case .memory:
            return Formatters.formatPercentage(snapshot.memory.usedPercentage, precision: 0)
        case .cpu:
            return Formatters.formatPercentage(snapshot.cpu.totalPercentage, precision: 0)
        case .network:
            return formatNetworkRate(snapshot.network.downloadBytesPerSec)
        case .battery:
            return "\(snapshot.battery.percentage)%"
        case .uptime:
            return formatUptime(snapshot.uptime.uptimeSeconds)
        }
    }

    /// Drops the minutes after a day, to fit the column.
    static func formatUptime(_ seconds: TimeInterval) -> String {
        let hours = Int(seconds) / 3600
        return hours >= 24 ? "\(hours / 24)d \(hours % 24)h" : Formatters.formatUptime(seconds: seconds)
    }

    static func formatNetworkRate(_ bytesPerSec: Double) -> String {
        if bytesPerSec < 1024 { return "\(Int(bytesPerSec))B" }
        if bytesPerSec < 1024 * 1024 { return String(format: "%.0fK", bytesPerSec / 1024) }
        let megabytes = bytesPerSec / (1024 * 1024)
        if megabytes < 99.95 { return String(format: "%.1fM", megabytes) }
        if megabytes < 1000 { return String(format: "%.0fM", megabytes) }
        return String(format: "%.1fG", megabytes / 1024)
    }
}
