import XCTest
@testable import MiniOrbit

final class MapStateTests: XCTestCase {
    func testDimensionFollowsActualPitch() {
        XCTAssertEqual(MapDimension(pitch: 0), .flat)
        XCTAssertEqual(MapDimension(pitch: 5), .flat)
        XCTAssertEqual(MapDimension(pitch: 30), .tilted)
        XCTAssertEqual(MapDimension(pitch: MapDimension.tilted.pitch), .tilted)
    }

    func testTiltingOnlyZoomsInWhenTooFar() {
        XCTAssertEqual(MapDimension.tilted.cameraDistance(from: 800), 800)
        XCTAssertEqual(MapDimension.tilted.cameraDistance(from: 500_000), 10_000)
        XCTAssertEqual(MapDimension.flat.cameraDistance(from: 500_000), 500_000)
    }

    func testMapDetailFollowsHeatAndBattery() {
        func detail(_ state: ProcessInfo.ThermalState, low: Bool = false, battery: Float = 0.8, charging: Bool = false) -> MapDetail {
            MapDetail(thermalState: state, isLowPowerMode: low, batteryLevel: battery, isCharging: charging)
        }
        XCTAssertEqual(detail(.fair), .full)
        XCTAssertEqual(detail(.serious, charging: true), .minimal)
        XCTAssertEqual(detail(.nominal, low: true), .reduced)
        XCTAssertEqual(detail(.nominal, battery: 0.15), .reduced)
        XCTAssertEqual(detail(.nominal, battery: 0.15, charging: true), .full)
        // 模擬器讀不到電量。
        XCTAssertEqual(detail(.nominal, battery: -1), .full)
    }

    func testVehicleSitsLowWhileDriving() {
        for height: CGFloat in [667, 852] {
            let margins = MapLayout.phone.margins(isDriving: true, hasSelection: false, height: height)
            let center: CGFloat = (margins.top + height - margins.bottom) / 2
            XCTAssertEqual(center, height * 0.65, accuracy: 1)
        }
        XCTAssertEqual(MapLayout.phone.margins(isDriving: false, hasSelection: false, height: 667).top, 76)
        // 車機的可用範圍由系統決定。
        XCTAssertEqual(MapLayout.car.margins(isDriving: true, hasSelection: false, height: 400).top, 8)
    }

    func testLocateButtonCycle() {
        XCTAssertEqual(MapTracking.none.next, .follow)
        XCTAssertEqual(MapTracking.follow.next, .heading)
        XCTAssertEqual(MapTracking.heading.next, .follow)
    }

    func testDistanceText() {
        XCTAssertEqual(DistanceText.string(meters: 0), "0 公尺")
        XCTAssertEqual(DistanceText.string(meters: 347), "350 公尺")
        XCTAssertEqual(DistanceText.string(meters: 996), "1 公里")
        XCTAssertEqual(DistanceText.string(meters: 12_340), "12.3 公里")
    }
}
