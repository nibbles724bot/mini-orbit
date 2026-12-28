import CoreLocation
import XCTest
@testable import MiniOrbit

@MainActor
final class NavigationSessionTests: XCTestCase {
    private let voice = FakeVoice()
    private let location = LocationEngine()
    private let destination = Place(name: "終點", address: "", coordinate: Fixture.point(north: 2000, east: 1000))

    private func drivingSession(
        _ router: RouteProviding,
        rerouteTimeout: TimeInterval = 20
    ) async throws -> NavigationSession {
        let session = NavigationSession(
            location: location,
            router: router,
            voice: voice,
            rerouteTimeout: rerouteTimeout
        )
        session.replay(SimulatedTrack(route: Fixture.route()))
        try await wait { session.phase == .navigating }
        // 停掉自動行駛，改由測試逐點送出位置。
        session.simulator.stop()
        return session
    }

    private func drive(north: Double, east: Double, time: TimeInterval) {
        location.publish(Fixture.fix(north: north, east: east, time: time))
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("等待逾時")
    }

    func testPlanWithoutLocationExplainsWhy() {
        let session = NavigationSession(location: location, router: FakeRouter([]), voice: voice)
        session.plan(to: destination)
        XCTAssertEqual(session.phase, .preview)
        XCTAssertNotNil(session.message)
    }

    func testReroutesAndRetriesAfterFailure() async throws {
        let replacement = Fixture.route()
        let router = FakeRouter([[Fixture.route()], [], [replacement]])
        let session = try await drivingSession(router)

        drive(north: 500, east: 0, time: 0)
        for time in 1...3 { drive(north: 500, east: 200, time: Double(time)) }
        XCTAssertEqual(session.phase, .rerouting)
        try await wait { session.phase == .navigating }
        XCTAssertNotNil(session.message)

        // 冷卻時間內不重試。
        drive(north: 500, east: 200, time: 5)
        XCTAssertEqual(router.origins.count, 2)

        drive(north: 500, east: 200, time: 14)
        try await wait { session.phase == .navigating }
        XCTAssertEqual(router.origins.count, 3)
        XCTAssertEqual(session.selectedRouteID, replacement.id)
        XCTAssertNil(session.message)
        XCTAssertEqual(voice.spoken.last, "已重新規劃路線")
        session.stop()
    }

    func testVehicleSnapsToRoute() async throws {
        let session = try await drivingSession(FakeRouter([[Fixture.route()]]))
        drive(north: 500, east: 15, time: 0)
        let vehicle = try XCTUnwrap(session.vehicle?.coordinate)
        XCTAssertLessThan(vehicle.distance(to: Fixture.point(north: 500, east: 0)), 1)
        session.stop()
        XCTAssertNil(session.vehicle)
    }

    func testReturningToRouteClearsFailure() async throws {
        let session = try await drivingSession(FakeRouter([[Fixture.route()], []]))
        drive(north: 500, east: 0, time: 0)
        for time in 1...3 { drive(north: 500, east: 200, time: Double(time)) }
        try await wait { session.phase == .navigating }
        XCTAssertNotNil(session.message)
        drive(north: 520, east: 0, time: 4)
        XCTAssertNil(session.message)
        session.stop()
    }

    func testStalledRerouteTimesOut() async throws {
        let session = try await drivingSession(StalledRouter(first: [Fixture.route()]), rerouteTimeout: 0.1)
        drive(north: 500, east: 0, time: 0)
        for time in 1...3 { drive(north: 500, east: 200, time: Double(time)) }
        XCTAssertEqual(session.phase, .rerouting)
        try await wait { session.phase == .navigating }
        XCTAssertNotNil(session.message)
        session.stop()
    }

    func testRepeatOmitsDistanceAtTheTurn() async throws {
        let session = try await drivingSession(FakeRouter([[Fixture.route()]]))
        drive(north: 1995, east: 0, time: 0)
        session.repeatInstruction()
        XCTAssertEqual(voice.spoken.last, "右轉")
        session.stop()
    }

    func testArrivalEndsTrip() async throws {
        let session = try await drivingSession(FakeRouter([[Fixture.route()]]))
        drive(north: 2000, east: 500, time: 0)
        drive(north: 2000, east: 990, time: 1)
        XCTAssertEqual(session.phase, .arrived)
        XCTAssertEqual(voice.spoken.last, "已抵達目的地")
        session.stop()
        XCTAssertEqual(session.phase, .idle)
    }

    func testMuteSilencesPrompts() async throws {
        let session = try await drivingSession(FakeRouter([[Fixture.route()]]))
        session.isMuted = true
        let count = voice.spoken.count
        drive(north: 1000, east: 0, time: 0)
        drive(north: 1800, east: 0, time: 1)
        XCTAssertEqual(voice.spoken.count, count)
        XCTAssertEqual(session.guidance?.distanceToManeuver ?? 0, 200, accuracy: 3)
        session.stop()
    }

    /// 使用真實定位流程（非模擬），由測試送出位置。
    private func liveSession(_ router: FakeRouter) async throws -> NavigationSession {
        let session = NavigationSession(location: location, router: router, voice: voice)
        drive(north: 0, east: 0, time: 0)
        session.plan(to: destination)
        try await wait { session.phase == .preview }
        session.start(simulated: false)
        return session
    }

    func testCoastsThroughTunnel() async throws {
        let session = try await liveSession(FakeRouter([[Fixture.route()]]))
        drive(north: 500, east: 0, time: 1)
        session.coast(at: .now.addingTimeInterval(1))
        XCTAssertFalse(session.isCoasting)

        session.coast(at: .now.addingTimeInterval(60))
        XCTAssertTrue(session.isCoasting)
        XCTAssertEqual(session.guidance?.distanceToManeuver ?? 0, 900, accuracy: 15)
        // 誤差過大的定位不會中斷推估。
        location.publish(Fixture.fix(north: 0, east: 900, accuracy: 800, time: 61))
        XCTAssertTrue(session.isCoasting)
        // 不會推估到轉彎之後。
        session.coast(at: .now.addingTimeInterval(600))
        XCTAssertEqual(session.guidance?.distanceToManeuver ?? 0, 60, accuracy: 1)

        // 推估過頭，訊號恢復後仍在路線上。
        drive(north: 900, east: 0, time: 62)
        XCTAssertFalse(session.isCoasting)
        XCTAssertEqual(session.phase, .navigating)
        XCTAssertEqual(session.guidance?.distanceToManeuver ?? 0, 1100, accuracy: 5)
        session.stop()
    }

    func testStoppedCarDoesNotCoast() async throws {
        let session = try await liveSession(FakeRouter([[Fixture.route()]]))
        location.publish(Fixture.fix(north: 500, east: 0, speed: 0, time: 1))
        session.coast(at: .now.addingTimeInterval(60))
        XCTAssertFalse(session.isCoasting)
        session.stop()
    }

    func testTravelTimeFollowsTraffic() async throws {
        // 其餘 2 公里的最新時間為 600 秒；長度不同的路線不採用。
        func remaining(_ length: Double, _ time: TimeInterval) -> RoutePlan {
            RoutePlan(
                name: "", travelTime: time, hasTolls: false,
                geometry: RouteGeometry(coordinates: [Fixture.origin, Fixture.point(north: length, east: 0)]), steps: []
            )
        }
        let router = FakeRouter([[Fixture.route()], [remaining(5000, 100), remaining(2000, 600)]])
        let session = try await liveSession(router)
        drive(north: 900, east: 0, time: 1)
        XCTAssertEqual(session.guidance?.remainingTime ?? 0, 210, accuracy: 3)
        drive(north: 1000, east: 0, time: 302)
        try await wait { (session.guidance?.remainingTime ?? 0) > 500 }
        XCTAssertEqual(session.guidance?.remainingTime ?? 0, 600, accuracy: 3)
        session.stop()
    }

    func testBackgroundModesAreDeclared() {
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        XCTAssertEqual(Set(modes ?? []), ["location", "audio"])
    }
}
