import XCTest
import IOKit.ps
@testable import PulseBar

final class BatteryTests: XCTestCase {
    /// Layout captured from an M4 MacBook Pro on macOS 27: capacities nested in
    /// `BatteryData`, temperature only on the battery pack child entry.
    func testReadsNestedLayoutFromRecentMacOS() {
        let registry: [String: Any] = [
            "CycleCount": 126,
            "DesignCycleCount9C": 1000,
            "Voltage": 13265,
            "Amperage": 0,
            "FullyCharged": true,
            "AvgTimeToEmpty": 65535,
            "BatteryData": [
                "AppleRawMaxCapacity": 4527,
                "DesignCapacity": 4629,
                "NominalChargeCapacity": 4654,
                "MaxCapacity": 100,
            ],
            "PowerTelemetryData": ["SystemLoad": 5356, "SystemPowerIn": 5356],
        ]
        let pack: [String: Any] = ["Temperature": 3129, "DesignCapacity": 4629]

        let details = BatteryReader.makeDetails(
            registry: registry,
            packData: pack,
            powerSource: [kIOPSIsChargedKey as String: true],
            isPluggedIn: true,
            adapterWatts: 35
        )

        XCTAssertEqual(details.cycleCount, 126)
        XCTAssertEqual(details.designCycleCount, 1000)
        // Matches System Settings: nominal 4654 / design 4629 is over 100%, shown as 100%.
        XCTAssertEqual(details.healthPercent, 100)
        // The capacity shown beside health is the same one health is computed from.
        XCTAssertEqual(details.fullChargeCapacity, 4654)
        XCTAssertEqual(details.designCapacity, 4629)
        XCTAssertEqual(details.temperatureCelsius ?? 0, 31.29, accuracy: 0.001)
        XCTAssertEqual(details.voltage ?? 0, 13.265, accuracy: 0.0001)
        XCTAssertEqual(details.batteryWatts ?? -1, 0, accuracy: 0.0001)
        XCTAssertEqual(details.systemWatts ?? 0, 5.356, accuracy: 0.0001)
        XCTAssertEqual(details.adapterWatts, 35)
        XCTAssertNil(details.minutesToEmpty, "65535 means unknown")
        XCTAssertTrue(details.isFullyCharged)
        XCTAssertNil(details.serviceAdvice)
    }

    /// Older macOS (and Intel Macs) publish everything on the service entry.
    func testReadsTopLevelLayoutWhileDischarging() {
        let registry: [String: Any] = [
            "CycleCount": 812,
            "DesignCapacity": 5000,
            "NominalChargeCapacity": 3900,
            "AppleRawMaxCapacity": 3850,
            "Temperature": 3460,
            "Voltage": 11_800,
            // -1200 mA as an unsigned 64-bit value.
            "Amperage": NSNumber(value: UInt64.max - 1199),
        ]

        let details = BatteryReader.makeDetails(
            registry: registry,
            packData: nil,
            powerSource: [kIOPSTimeToEmptyKey as String: 192],
            isPluggedIn: false,
            adapterWatts: nil
        )

        XCTAssertEqual(details.healthPercent, 78)
        XCTAssertEqual(details.fullChargeCapacity, 3900)
        XCTAssertEqual(details.temperatureCelsius ?? 0, 34.6, accuracy: 0.001)
        XCTAssertEqual(details.batteryWatts ?? 0, -14.16, accuracy: 0.001)
        // No telemetry: the battery's output is what the Mac draws.
        XCTAssertEqual(details.systemWatts ?? 0, 14.16, accuracy: 0.001)
        XCTAssertEqual(details.minutesToEmpty, 192)
        XCTAssertFalse(details.isFullyCharged)
    }

    func testSignedCurrentHandlesUnsignedEncodings() {
        XCTAssertEqual(BatteryReader.signedMilliamps(NSNumber(value: 2500)), 2500)
        XCTAssertEqual(BatteryReader.signedMilliamps(NSNumber(value: -800)), -800)
        XCTAssertEqual(BatteryReader.signedMilliamps(NSNumber(value: UInt32.max - 499)), -500)
        XCTAssertEqual(BatteryReader.signedMilliamps(NSNumber(value: UInt64.max - 499)), -500)
        XCTAssertNil(BatteryReader.signedMilliamps(NSNumber(value: 900_000)))
        XCTAssertNil(BatteryReader.signedMilliamps(nil))
    }

    func testIgnoresEstimatesStillBeingCalculated() {
        let details = BatteryReader.makeDetails(
            registry: [:],
            packData: nil,
            powerSource: [kIOPSTimeToEmptyKey as String: -1, kIOPSTimeToFullChargeKey as String: 0],
            isPluggedIn: false,
            adapterWatts: nil
        )
        XCTAssertNil(details.minutesToEmpty)
        XCTAssertNil(details.minutesToFull)
        XCTAssertNil(details.healthPercent, "No design capacity, no health figure")
        XCTAssertNil(details.temperatureCelsius)
        XCTAssertNil(details.systemWatts)
    }

    func testReadsMaximumCapacityFromPowerReport() {
        let report = """
        {"SPPowerDataType": [{"_name": "spbattery_information", "sppower_battery_health_info": {
          "sppower_battery_cycle_count": 146, "sppower_battery_health_maximum_capacity": "97%"}}]}
        """
        XCTAssertEqual(MaximumCapacityReader.parse(Data(report.utf8)), 97)
        XCTAssertNil(MaximumCapacityReader.parse(Data(#"{"SPPowerDataType": [{"_name": "x"}]}"#.utf8)))
        XCTAssertNil(MaximumCapacityReader.parse(Data()))
    }

    func testFollowsMacOSWhenItHasNoTimeEstimate() {
        // Captured at 100% while topping up: the chip guesses, macOS doesn't.
        let details = BatteryReader.makeDetails(
            registry: ["AvgTimeToFull": 25, "AvgTimeToEmpty": 300],
            packData: nil,
            powerSource: [
                kIOPSTimeToFullChargeKey as String: -1,
                kIOPSTimeToEmptyKey as String: 0,
                kIOPSIsFinishingChargeKey as String: true
            ],
            isPluggedIn: true,
            adapterWatts: nil
        )
        XCTAssertNil(details.minutesToFull)
        XCTAssertNil(details.minutesToEmpty)
        XCTAssertTrue(details.isFinishingCharge)
    }

    func testServiceAdvice() {
        let checkBattery = BatteryReader.makeDetails(
            registry: [:], packData: nil,
            powerSource: ["BatteryHealthCondition": "Check Battery"],
            isPluggedIn: true, adapterWatts: nil
        )
        XCTAssertEqual(checkBattery.serviceAdvice, "Service Recommended")

        let poor = BatteryReader.makeDetails(
            registry: [:], packData: nil,
            powerSource: [kIOPSBatteryHealthKey as String: "Poor"],
            isPluggedIn: true, adapterWatts: nil
        )
        XCTAssertEqual(poor.serviceAdvice, "Service Recommended")
    }

    func testChargeState() {
        XCTAssertEqual(BatterySample(percentage: 60, isCharging: true, isPluggedIn: true).chargeState, .charging)
        XCTAssertEqual(BatterySample(percentage: 60, isCharging: false, isPluggedIn: false).chargeState, .onBattery)
        XCTAssertEqual(BatterySample(percentage: 80, isCharging: false, isPluggedIn: true).chargeState, .notCharging)
        XCTAssertEqual(BatterySample(percentage: 100, isCharging: false, isPluggedIn: true).chargeState, .charged)
        XCTAssertEqual(
            BatterySample(percentage: 99, isCharging: false, isPluggedIn: true,
                          details: BatteryDetails(isFullyCharged: true)).chargeState,
            .charged
        )
    }

    func testDurationAndWattFormatting() {
        XCTAssertEqual(Formatters.formatDuration(minutes: 192), "3h 12m")
        XCTAssertEqual(Formatters.formatDuration(minutes: 45), "45m")
        XCTAssertEqual(Formatters.formatWatts(5.356), "5.4 W")
        XCTAssertEqual(Formatters.formatWatts(-14.16), "14 W")
    }

    func testLiveReaderIsConsistent() {
        let sample = BatteryReader().sample(includeDetails: true)
        if sample.isPresent {
            XCTAssertNotNil(sample.details)
            XCTAssertTrue((0...100).contains(sample.percentage))
            if let health = sample.details?.healthPercent {
                XCTAssertTrue((1...100).contains(health))
            }
        } else {
            XCTAssertNil(sample.details)
        }
    }
}
