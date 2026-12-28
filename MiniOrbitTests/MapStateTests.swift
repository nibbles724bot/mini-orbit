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

    func testLocateButtonCycle() {
        XCTAssertEqual(MapTracking.none.next, .follow)
        XCTAssertEqual(MapTracking.follow.next, .heading)
        XCTAssertEqual(MapTracking.heading.next, .follow)
    }

    func testDistanceText() {
        XCTAssertEqual(DistanceText.string(meters: 0), "0 公尺")
        XCTAssertEqual(DistanceText.string(meters: 347), "350 公尺")
        XCTAssertEqual(DistanceText.string(meters: 996), "1.0 公里")
        XCTAssertEqual(DistanceText.string(meters: 12_340), "12.3 公里")
    }
}
