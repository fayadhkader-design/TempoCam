import CoreGraphics
import XCTest
@testable import TempoCam

final class CameraPresetsTests: XCTestCase {
    func testTimelapseSpeedPresetIntervalsAndFallback() {
        XCTAssertEqual(TimelapseSpeedPreset.fast10x.frameIntervalSeconds, 10.0 / 15.0, accuracy: 0.001)
        XCTAssertEqual(TimelapseSpeedPreset.standard15x.frameIntervalSeconds, 1.0, accuracy: 0.001)
        XCTAssertEqual(TimelapseSpeedPreset.hyper30x.frameIntervalSeconds, 2.0, accuracy: 0.001)
        XCTAssertEqual(TimelapseSpeedPreset.fromStored("30x"), .hyper30x)
        XCTAssertEqual(TimelapseSpeedPreset.fromStored("invalid"), .standard15x)
    }

    func testCameraLensAvailableOptionsAndMultiCameraZoomMath() {
        XCTAssertEqual(CameraLensOption.availableOptions(supportsUltraWide: true), [.ultraWide, .wide, .tele])
        XCTAssertEqual(CameraLensOption.availableOptions(supportsUltraWide: false), [.wide, .tele])

        // Apple Triple/DualWide camera uses zoomFactor 2.0 as 1x baseline
        XCTAssertEqual(CameraLensOption.ultraWide.deviceZoomFactor(wideBaseline: 2.0, minZoom: 1.0, maxZoom: 8.0), 1.0, accuracy: 0.001)
        XCTAssertEqual(CameraLensOption.wide.deviceZoomFactor(wideBaseline: 2.0, minZoom: 1.0, maxZoom: 8.0), 2.0, accuracy: 0.001)
        XCTAssertEqual(CameraLensOption.tele.deviceZoomFactor(wideBaseline: 2.0, minZoom: 1.0, maxZoom: 8.0), 4.0, accuracy: 0.001)

        // Single lens clamps cleanly within min/max bounds
        XCTAssertEqual(CameraLensOption.ultraWide.deviceZoomFactor(wideBaseline: 1.0, minZoom: 1.0, maxZoom: 5.0), 1.0, accuracy: 0.001)
        XCTAssertEqual(CameraLensOption.tele.deviceZoomFactor(wideBaseline: 4.0, minZoom: 1.0, maxZoom: 6.0), 6.0, accuracy: 0.001)
    }
}
