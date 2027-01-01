import Foundation
import IOKit
import IOKit.ps

public final class BatteryReader: @unchecked Sendable {
    public init() {}

    /// Level and charging state come from IOPowerSources, which is cheap enough
    /// for the menu bar. `includeDetails` adds health, power and timing from the
    /// AppleSmartBattery registry entry, which only the dashboard shows.
    public func sample(includeDetails: Bool = false) -> BatterySample {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              !sources.isEmpty else {
            return Self.noBattery
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            // Skip UPS units and other external power sources.
            if let type = description[kIOPSTypeKey as String] as? String,
               type != (kIOPSInternalBatteryType as String) {
                continue
            }

            let currentCap = description[kIOPSCurrentCapacityKey as String] as? Int ?? 100
            let maxCap = description[kIOPSMaxCapacityKey as String] as? Int ?? 100
            let isCharging = description[kIOPSIsChargingKey as String] as? Bool ?? false
            let powerSourceState = description[kIOPSPowerSourceStateKey as String] as? String ?? ""
            let isPluggedIn = (powerSourceState == (kIOPSACPowerValue as String))
            let condition = description[kIOPSBatteryHealthKey as String] as? String ?? "Normal"

            let percent = maxCap > 0 ? Int((Double(currentCap) / Double(maxCap)) * 100) : currentCap

            var details: BatteryDetails?
            if includeDetails {
                let registry = Self.readRegistry()
                details = Self.makeDetails(
                    registry: registry.service,
                    packData: registry.pack,
                    powerSource: description,
                    isPluggedIn: isPluggedIn,
                    adapterWatts: isPluggedIn ? Self.adapterWatts() : nil
                )
                switch MaximumCapacityReader.shared.current() {
                case .percent(let percent): details?.healthPercent = percent
                // Better no figure for a moment than one that then changes.
                case .pending: details?.healthPercent = nil
                case .unavailable: break
                }
            }

            return BatterySample(
                percentage: max(0, min(100, percent)),
                isCharging: isCharging,
                isPluggedIn: isPluggedIn,
                powerSource: isPluggedIn ? "AC Power" : "Battery Power",
                condition: condition,
                isPresent: true,
                details: details,
                timestamp: Date()
            )
        }

        return Self.noBattery
    }

    /// Desktop Macs have no battery.
    private static var noBattery: BatterySample {
        BatterySample(
            percentage: 100,
            isCharging: false,
            isPluggedIn: true,
            powerSource: "AC Power",
            condition: "Normal",
            isPresent: false,
            timestamp: Date()
        )
    }

    // MARK: - Registry

    /// Keys read one by one: much cheaper than copying the whole entry, which
    /// also carries large report legends and lifetime blobs.
    private static let registryKeys = [
        "CycleCount", "DesignCycleCount9C", "DesignCapacity", "NominalChargeCapacity",
        "AppleRawMaxCapacity", "Temperature", "VirtualTemperature", "Voltage",
        "AppleRawBatteryVoltage", "Amperage", "InstantAmperage", "FullyCharged",
        "AvgTimeToEmpty", "AvgTimeToFull", "BatteryData", "PowerTelemetryData",
    ]

    private static func readRegistry() -> (service: [String: Any], pack: [String: Any]?) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return ([:], nil) }
        defer { IOObjectRelease(service) }

        var values: [String: Any] = [:]
        for key in registryKeys {
            if let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() {
                values[key] = value
            }
        }

        // Recent macOS keeps temperature (and on some Macs the capacities) only on
        // the AppleSmartBatteryPack child entry, so read it when they're missing.
        let topData = values["BatteryData"] as? [String: Any] ?? [:]
        let needsPack = values["Temperature"] == nil && topData["Temperature"] == nil
        return (values, needsPack ? readPackData(of: service) : nil)
    }

    private static func readPackData(of service: io_registry_entry_t) -> [String: Any]? {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        while case let child = IOIteratorNext(iterator), child != IO_OBJECT_NULL {
            defer { IOObjectRelease(child) }
            if let data = IORegistryEntryCreateCFProperty(child, "BatteryData" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
               data["Temperature"] != nil || data["DesignCapacity"] != nil {
                return data
            }
        }
        return nil
    }

    private static func adapterWatts() -> Int? {
        guard let adapter = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any],
              let watts = adapter[kIOPSPowerAdapterWattsKey as String] as? Int,
              watts > 0 else { return nil }
        return watts
    }

    // MARK: - Parsing

    /// Builds the details from raw registry and power-source values. Pure, so
    /// tests can feed it dictionaries captured from different Macs.
    ///
    /// Each key is looked up on the service entry first, then in its
    /// `BatteryData` dictionary, then in the battery pack's `BatteryData`:
    /// older macOS publishes everything at the top level, newer releases nest it.
    static func makeDetails(
        registry: [String: Any],
        packData: [String: Any]?,
        powerSource: [String: Any],
        isPluggedIn: Bool,
        adapterWatts: Int?
    ) -> BatteryDetails {
        let nested = registry["BatteryData"] as? [String: Any] ?? [:]
        func raw(_ key: String) -> NSNumber? {
            (registry[key] as? NSNumber) ?? (nested[key] as? NSNumber) ?? (packData?[key] as? NSNumber)
        }
        func int(_ key: String) -> Int? { raw(key)?.intValue }

        var details = BatteryDetails()

        details.cycleCount = int("CycleCount").flatMap { $0 >= 0 ? $0 : nil }
        details.designCycleCount = int("DesignCycleCount9C").flatMap { $0 > 0 ? $0 : nil }

        // An estimate, used when macOS doesn't report its Maximum Capacity (see
        // `MaximumCapacityReader`): the nominal full charge, not the raw
        // temperature-dependent reading, against the design capacity.
        let design = int("DesignCapacity").flatMap { $0 > 0 ? $0 : nil }
        let nominal = (int("NominalChargeCapacity") ?? int("AppleRawMaxCapacity")).flatMap { $0 > 0 ? $0 : nil }
        details.designCapacity = design
        details.fullChargeCapacity = nominal
        if let design, let nominal {
            details.healthPercent = min(100, Int((Double(nominal) / Double(design) * 100).rounded()))
        }

        // Hundredths of a degree Celsius.
        if let centi = int("Temperature") ?? int("VirtualTemperature") {
            let celsius = Double(centi) / 100
            if (-20...100).contains(celsius) { details.temperatureCelsius = celsius }
        }

        let millivolts = (int("Voltage") ?? int("AppleRawBatteryVoltage")).flatMap { $0 > 0 ? $0 : nil }
        details.voltage = millivolts.map { Double($0) / 1000 }
        let milliamps = signedMilliamps(raw("Amperage") ?? raw("InstantAmperage"))
        if let millivolts, let milliamps {
            details.batteryWatts = Double(millivolts) * Double(milliamps) / 1_000_000
        }

        // SystemLoad is the Mac's total draw in milliwatts, whatever feeds it.
        let telemetry = registry["PowerTelemetryData"] as? [String: Any] ?? [:]
        if let load = (telemetry["SystemLoad"] as? NSNumber)?.intValue, load > 0, load < 1_000_000 {
            details.systemWatts = Double(load) / 1000
        } else if !isPluggedIn, let battery = details.batteryWatts, battery < 0 {
            details.systemWatts = -battery
        }
        details.adapterWatts = adapterWatts

        // When macOS has no estimate yet, neither do we: the battery chip's own
        // guess would contradict the battery menu. It's only for a missing key.
        details.minutesToEmpty = minutes(powerSource[kIOPSTimeToEmptyKey as String] ?? raw("AvgTimeToEmpty"))
        details.minutesToFull = minutes(powerSource[kIOPSTimeToFullChargeKey as String] ?? raw("AvgTimeToFull"))
        details.isFinishingCharge = powerSource[kIOPSIsFinishingChargeKey as String] as? Bool ?? false

        details.isFullyCharged = (powerSource[kIOPSIsChargedKey as String] as? Bool)
            ?? (raw("FullyCharged")?.boolValue ?? false)

        if let condition = powerSource["BatteryHealthCondition"] as? String, !condition.isEmpty {
            details.serviceAdvice = condition == "Check Battery" ? "Service Recommended" : condition
        } else if let health = powerSource[kIOPSBatteryHealthKey as String] as? String,
                  health == "Poor" || health == "Check Battery" {
            details.serviceAdvice = "Service Recommended"
        }

        return details
    }

    /// Current is signed, but some firmware publishes it as an unsigned 32-bit
    /// value, so -500 mA can arrive as 4294966796.
    static func signedMilliamps(_ number: NSNumber?) -> Int? {
        guard let number else { return nil }
        var value = number.int64Value
        if value > Int64(Int32.max), value <= Int64(UInt32.max) {
            value -= Int64(UInt32.max) + 1
        }
        // Anything beyond ±20 A is garbage, not a laptop battery.
        guard abs(value) <= 20_000 else { return nil }
        return Int(value)
    }

    /// Minutes, where -1 means "still estimating" and 65535 means "unknown".
    private static func minutes(_ value: Any?) -> Int? {
        guard let minutes = (value as? NSNumber)?.intValue, minutes > 0, minutes < 65535 else { return nil }
        return minutes
    }
}
