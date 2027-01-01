import Foundation

public enum MemoryPressureLevel: String, Codable, Sendable {
    case normal = "Normal"
    case warning = "Warning"
    case critical = "Critical"

    public var colorName: String {
        switch self {
        case .normal: return "green"
        case .warning: return "yellow"
        case .critical: return "red"
        }
    }
}

public enum ThermalStateLevel: String, Codable, Sendable {
    case nominal = "Nominal"
    case fair = "Fair"
    case serious = "Serious"
    case critical = "Critical"

    public var statusDescription: String {
        switch self {
        case .nominal: return "Cool & Healthy"
        case .fair: return "Elevated Load"
        case .serious: return "Heavy Throttling Risk"
        case .critical: return "Thermal Throttling Active"
        }
    }
}

public struct CPUSample: Identifiable, Sendable {
    public let id = UUID()
    public let userPercentage: Double
    public let systemPercentage: Double
    public let idlePercentage: Double
    public let totalPercentage: Double
    public let chipModel: String
    public let coreCount: Int
    public let timestamp: Date

    public init(
        userPercentage: Double = 0,
        systemPercentage: Double = 0,
        idlePercentage: Double = 100,
        totalPercentage: Double = 0,
        chipModel: String = "Apple Silicon",
        coreCount: Int = 8,
        timestamp: Date = Date()
    ) {
        self.userPercentage = userPercentage
        self.systemPercentage = systemPercentage
        self.idlePercentage = idlePercentage
        self.totalPercentage = totalPercentage
        self.chipModel = chipModel
        self.coreCount = coreCount
        self.timestamp = timestamp
    }
}

public struct MemorySample: Identifiable, Sendable {
    public let id = UUID()
    public let usedBytes: UInt64
    public let totalBytes: UInt64
    public let freeBytes: UInt64
    public let compressedBytes: UInt64
    public let wiredBytes: UInt64
    public let swapUsedBytes: UInt64
    public let pressureLevel: MemoryPressureLevel
    public let timestamp: Date

    public var usedPercentage: Double {
        guard totalBytes > 0 else { return 0 }
        return (Double(usedBytes) / Double(totalBytes)) * 100.0
    }

    public init(
        usedBytes: UInt64 = 0,
        totalBytes: UInt64 = 16 * 1024 * 1024 * 1024,
        freeBytes: UInt64 = 0,
        compressedBytes: UInt64 = 0,
        wiredBytes: UInt64 = 0,
        swapUsedBytes: UInt64 = 0,
        pressureLevel: MemoryPressureLevel = .normal,
        timestamp: Date = Date()
    ) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.compressedBytes = compressedBytes
        self.wiredBytes = wiredBytes
        self.swapUsedBytes = swapUsedBytes
        self.pressureLevel = pressureLevel
        self.timestamp = timestamp
    }
}

public struct DiskSample: Identifiable, Sendable {
    public let id = UUID()
    public let volumeName: String
    public let usedBytes: UInt64
    public let totalBytes: UInt64
    public let freeBytes: UInt64
    public let readBytesPerSec: Double
    public let writeBytesPerSec: Double
    public let isBootVolume: Bool
    public let timestamp: Date

    public var usedPercentage: Double {
        guard totalBytes > 0 else { return 0 }
        return (Double(usedBytes) / Double(totalBytes)) * 100.0
    }

    public init(
        volumeName: String = "Macintosh HD",
        usedBytes: UInt64 = 0,
        totalBytes: UInt64 = 1,
        freeBytes: UInt64 = 0,
        readBytesPerSec: Double = 0,
        writeBytesPerSec: Double = 0,
        isBootVolume: Bool = true,
        timestamp: Date = Date()
    ) {
        self.volumeName = volumeName
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.freeBytes = freeBytes
        self.readBytesPerSec = readBytesPerSec
        self.writeBytesPerSec = writeBytesPerSec
        self.isBootVolume = isBootVolume
        self.timestamp = timestamp
    }
}

public struct NetworkSample: Identifiable, Sendable {
    public let id = UUID()
    public let downloadBytesPerSec: Double
    public let uploadBytesPerSec: Double
    public let interfaceName: String
    public let localIPAddress: String
    public let timestamp: Date

    public init(
        downloadBytesPerSec: Double = 0,
        uploadBytesPerSec: Double = 0,
        interfaceName: String = "Wi-Fi",
        localIPAddress: String = "127.0.0.1",
        timestamp: Date = Date()
    ) {
        self.downloadBytesPerSec = downloadBytesPerSec
        self.uploadBytesPerSec = uploadBytesPerSec
        self.interfaceName = interfaceName
        self.localIPAddress = localIPAddress
        self.timestamp = timestamp
    }
}

public struct FanSample: Identifiable, Sendable {
    public let id = UUID()
    public let fanCount: Int
    /// Current speed of each fan in RPM, in SMC order. Empty when unreadable.
    public let fanSpeeds: [Double]
    /// Each fan's rated maximum RPM, when the SMC reports it.
    public let maxSpeeds: [Double]
    public let isFanless: Bool
    public let statusDescription: String
    public let timestamp: Date

    public init(
        fanCount: Int = 0,
        fanSpeeds: [Double] = [],
        maxSpeeds: [Double] = [],
        isFanless: Bool = true,
        statusDescription: String = "No fan detected",
        timestamp: Date = Date()
    ) {
        self.fanCount = fanCount
        self.fanSpeeds = fanSpeeds
        self.maxSpeeds = maxSpeeds
        self.isFanless = isFanless
        self.statusDescription = statusDescription
        self.timestamp = timestamp
    }

    /// Apple Silicon fans stop completely at low load and report ~0 RPM.
    public var allStopped: Bool { !fanSpeeds.isEmpty && fanSpeeds.allSatisfy { $0 < 1 } }

    /// Fan `index`'s speed as a fraction of its maximum (0–1), if both are known.
    public func load(_ index: Int) -> Double? {
        guard fanSpeeds.indices.contains(index), maxSpeeds.indices.contains(index), maxSpeeds[index] > 0 else { return nil }
        return min(1, max(0, fanSpeeds[index] / maxSpeeds[index]))
    }
}

public struct ThermalSample: Identifiable, Sendable {
    public let id = UUID()
    public let thermalState: ThermalStateLevel
    public let temperatureCelsius: Double?
    public let isAvailable: Bool
    public let label: String
    public let timestamp: Date

    public init(
        thermalState: ThermalStateLevel = .nominal,
        temperatureCelsius: Double? = nil,
        isAvailable: Bool = true,
        label: String = "Thermal State",
        timestamp: Date = Date()
    ) {
        self.thermalState = thermalState
        self.temperatureCelsius = temperatureCelsius
        self.isAvailable = isAvailable
        self.label = label
        self.timestamp = timestamp
    }
}

public struct BatterySample: Identifiable, Sendable {
    public let id = UUID()
    public let percentage: Int
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let powerSource: String
    public let condition: String
    public let isPresent: Bool
    /// Health, power and timing details. Read only while the dashboard is open.
    public let details: BatteryDetails?
    public let timestamp: Date

    public init(
        percentage: Int = 100,
        isCharging: Bool = false,
        isPluggedIn: Bool = true,
        powerSource: String = "AC Power",
        condition: String = "Normal",
        isPresent: Bool = true,
        details: BatteryDetails? = nil,
        timestamp: Date = Date()
    ) {
        self.percentage = percentage
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.powerSource = powerSource
        self.condition = condition
        self.isPresent = isPresent
        self.details = details
        self.timestamp = timestamp
    }

    public enum ChargeState: Sendable, Equatable {
        case charging
        case charged
        /// Plugged in but held below full (Optimized Charging or a charge limit).
        case notCharging
        case onBattery
    }

    public var chargeState: ChargeState {
        if isCharging { return .charging }
        guard isPluggedIn else { return .onBattery }
        return (details?.isFullyCharged ?? false) || percentage >= 100 ? .charged : .notCharging
    }
}

/// What the battery reports about its health and power flow. Every field is
/// optional because different Macs and macOS versions publish different keys.
public struct BatteryDetails: Sendable, Equatable {
    public var cycleCount: Int?
    /// Cycles the battery is rated for (1000 on recent MacBooks).
    public var designCycleCount: Int?
    /// "Maximum Capacity" from System Settings, or an estimate where macOS has none.
    public var healthPercent: Int?
    /// What a full charge holds today, in mAh.
    public var fullChargeCapacity: Int?
    public var designCapacity: Int?
    public var temperatureCelsius: Double?
    public var voltage: Double?
    /// Power flowing into the battery, in watts: positive while charging,
    /// negative while it runs the Mac.
    public var batteryWatts: Double?
    /// What the whole Mac draws, in watts. The battery chip updates it about once a minute.
    public var systemWatts: Double?
    /// Rated power of the connected adapter.
    public var adapterWatts: Int?
    public var minutesToEmpty: Int?
    public var minutesToFull: Int?
    public var isFullyCharged: Bool
    /// Topping up the last bit, when macOS gives no time estimate.
    public var isFinishingCharge = false
    /// macOS's own advice when the battery needs attention, such as "Service Recommended".
    public var serviceAdvice: String?

    public init(
        cycleCount: Int? = nil,
        designCycleCount: Int? = nil,
        healthPercent: Int? = nil,
        fullChargeCapacity: Int? = nil,
        designCapacity: Int? = nil,
        temperatureCelsius: Double? = nil,
        voltage: Double? = nil,
        batteryWatts: Double? = nil,
        systemWatts: Double? = nil,
        adapterWatts: Int? = nil,
        minutesToEmpty: Int? = nil,
        minutesToFull: Int? = nil,
        isFullyCharged: Bool = false,
        serviceAdvice: String? = nil
    ) {
        self.cycleCount = cycleCount
        self.designCycleCount = designCycleCount
        self.healthPercent = healthPercent
        self.fullChargeCapacity = fullChargeCapacity
        self.designCapacity = designCapacity
        self.temperatureCelsius = temperatureCelsius
        self.voltage = voltage
        self.batteryWatts = batteryWatts
        self.systemWatts = systemWatts
        self.adapterWatts = adapterWatts
        self.minutesToEmpty = minutesToEmpty
        self.minutesToFull = minutesToFull
        self.isFullyCharged = isFullyCharged
        self.serviceAdvice = serviceAdvice
    }
}

public struct UptimeSample: Identifiable, Sendable {
    public let id = UUID()
    public let bootTime: Date
    public let uptimeSeconds: TimeInterval
    public let timestamp: Date

    public init(
        bootTime: Date = Date(),
        uptimeSeconds: TimeInterval = 0,
        timestamp: Date = Date()
    ) {
        self.bootTime = bootTime
        self.uptimeSeconds = uptimeSeconds
        self.timestamp = timestamp
    }
}

public struct GPUSample: Identifiable, Sendable {
    public let id = UUID()
    public let modelName: String
    public let coreCount: Int?
    public let isAvailable: Bool
    public let utilizationPercent: Double?
    /// Apple silicon only: share of time the GPU's render and tiler stages are busy.
    public let rendererPercent: Double?
    public let tilerPercent: Double?
    /// System memory the GPU driver currently has in use.
    public let memoryInUseBytes: UInt64?
    public let timestamp: Date

    public init(
        modelName: String = "Apple M-Series GPU",
        coreCount: Int? = nil,
        isAvailable: Bool = true,
        utilizationPercent: Double? = nil,
        rendererPercent: Double? = nil,
        tilerPercent: Double? = nil,
        memoryInUseBytes: UInt64? = nil,
        timestamp: Date = Date()
    ) {
        self.modelName = modelName
        self.coreCount = coreCount
        self.isAvailable = isAvailable
        self.utilizationPercent = utilizationPercent
        self.rendererPercent = rendererPercent
        self.tilerPercent = tilerPercent
        self.memoryInUseBytes = memoryInUseBytes
        self.timestamp = timestamp
    }
}
