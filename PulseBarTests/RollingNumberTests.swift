import SwiftUI
import XCTest
@testable import PulseBar

@MainActor
final class RollingNumberTests: XCTestCase {
    func testDigitsRollTheShortWay() {
        XCTAssertEqual(DigitStrip.steps(from: 3, to: 5), 2)
        XCTAssertEqual(DigitStrip.steps(from: 9, to: 0), 1)
        XCTAssertEqual(DigitStrip.steps(from: 0, to: 9), -1)
        XCTAssertEqual(DigitStrip.steps(from: 4, to: 4), 0)
    }

    func testEveryRollStaysOnTheStrip() {
        for old in 0...9 {
            for new in 0...9 {
                let end = DigitStrip.restingRow(for: new)
                let start = end - DigitStrip.steps(from: old, to: new)
                XCTAssertTrue((0..<DigitStrip.rows).contains(start), "\(old) to \(new)")
                XCTAssertEqual(DigitStrip.digit(inRow: start), old)
                XCTAssertEqual(DigitStrip.digit(inRow: end), new)
            }
        }
    }

    func testOnlyChangedDigitsAnimate() {
        func rolling(_ layer: CALayer) -> Int {
            (layer.animation(forKey: "roll") == nil ? 0 : 1) + (layer.sublayers ?? []).map(rolling).reduce(0, +)
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 30), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = RollingNumberView()
        window.contentView = view
        let color = NSColor.black.cgColor

        view.show("41%", size: 22, color: color, animated: true)
        XCTAssertEqual(rolling(view.layer!), 0, "first display")
        view.show("42%", size: 22, color: color, animated: true)
        XCTAssertEqual(rolling(view.layer!), 1, "only the last digit")
        view.show("53%", size: 22, color: color, animated: false)
        XCTAssertEqual(rolling(view.layer!), 0, "Reduce Motion")
    }

    func testMenuBarNumberIgnoresJitterButFollowsChanges() {
        XCTAssertEqual(MenuBarRenderer.steadied(61.6, shown: nil), 62)
        XCTAssertEqual(MenuBarRenderer.steadied(61.4, shown: 62), 62)
        XCTAssertEqual(MenuBarRenderer.steadied(61.1, shown: 62), 61)
        XCTAssertEqual(MenuBarRenderer.steadied(100, shown: 99), 100)
        XCTAssertEqual(MenuBarRenderer.steadied(0, shown: 1), 0)
    }

    func testSamplingPausesWhileDisplaysSleep() async throws {
        let coordinator = MetricsCoordinator.shared
        coordinator.setDisplaysAsleep(true)
        defer { coordinator.setDisplaysAsleep(false) }
        XCTAssertFalse(coordinator.isRunning)
        coordinator.restartSampling()
        XCTAssertFalse(coordinator.isRunning)
        coordinator.setDisplaysAsleep(false)
        XCTAssertTrue(coordinator.isRunning)
    }
}
