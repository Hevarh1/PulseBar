import XCTest
@testable import PulseBar

final class MemoryPressureTests: XCTestCase {
    func testKernelPressureLevelIsReadable() {
        // Every supported macOS publishes this sysctl without root.
        XCTAssertNotNil(MemoryReader.kernelPressureLevel())
    }
}
