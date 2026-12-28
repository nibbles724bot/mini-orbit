import XCTest
@testable import MiniOrbit

final class SimulationTests: XCTestCase {
    func testTimedTrack() throws {
        let track = try track("""
        <gpx><wpt lat="1" lon="1"/><trk><trkseg>
        <trkpt lat="25.000" lon="121.5"><time>2026-01-01T00:00:00Z</time></trkpt>
        <trkpt lat="25.001" lon="121.5"><time>2026-01-01T00:00:10.500Z</time></trkpt>
        </trkseg></trk></gpx>
        """)
        XCTAssertEqual(track.duration, 10.5, accuracy: 0.01)
        let sample = track.sample(at: 5.25)
        XCTAssertEqual(sample.coordinate.latitude, 25.0005, accuracy: 0.00001)
        XCTAssertEqual(sample.course, 0, accuracy: 0.1)
        XCTAssertEqual(sample.speed, 111.2 / 10.5, accuracy: 0.1)
        XCTAssertEqual(track.sample(at: 99).coordinate.latitude, 25.001, accuracy: 0.00001)
    }

    func testRouteWithoutTimesUsesDefaultSpeed() throws {
        let track = try track("""
        <gpx><rte><rtept lat="25.000" lon="121.5"/><rtept lat="25.001" lon="121.5"/></rte></gpx>
        """)
        XCTAssertEqual(track.duration, 111.2 / SimulatedTrack.defaultSpeed, accuracy: 0.1)
    }

    func testUnusableFiles() throws {
        XCTAssertThrowsError(try GPXParser.parse(Data("not xml".utf8)))
        XCTAssertThrowsError(try GPXParser.parse(Data("<gpx></gpx>".utf8)))
        let single = try GPXParser.parse(Data("<gpx><wpt lat=\"25\" lon=\"121\"/></gpx>".utf8))
        XCTAssertNil(SimulatedTrack(points: single))
    }

    private func track(_ xml: String) throws -> SimulatedTrack {
        try XCTUnwrap(SimulatedTrack(points: GPXParser.parse(Data(xml.utf8))))
    }
}
