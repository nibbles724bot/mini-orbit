import CoreLocation
import XCTest
@testable import MiniOrbit

/// 測試路線：向北 2 公里，右轉後向東 1 公里。
enum Fixture {
    static let origin = CLLocationCoordinate2D(latitude: 25, longitude: 121.5)

    static func point(north: Double, east: Double) -> CLLocationCoordinate2D {
        let metersPerDegree = 6_371_000 * Double.pi / 180
        return CLLocationCoordinate2D(
            latitude: origin.latitude + north / metersPerDegree,
            longitude: origin.longitude + east / (metersPerDegree * cos(origin.latitude * .pi / 180))
        )
    }

    static func fix(
        north: Double,
        east: Double,
        speed: Double = 10,
        accuracy: Double = 5,
        time: TimeInterval = 0
    ) -> CLLocation {
        CLLocation(
            coordinate: point(north: north, east: east),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: -1,
            course: 0,
            speed: speed,
            timestamp: Date(timeIntervalSinceReferenceDate: time)
        )
    }

    /// 每次都是空的，不影響 App 本身的設定。
    static func defaults() -> UserDefaults {
        let name = "test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    static func route() -> RoutePlan {
        let geometry = RouteGeometry(coordinates: [origin, point(north: 2000, east: 0), point(north: 2000, east: 1000)])
        return RoutePlan(
            name: "測試",
            travelTime: 300,
            hasTolls: false,
            geometry: geometry,
            steps: [
                RouteStep(instruction: "右轉", position: 2000, turn: Turn(geometry: geometry, at: 2000)),
                RouteStep(instruction: "抵達", position: geometry.length, turn: .arrive),
            ]
        )
    }
}

final class NavigationTrackerTests: XCTestCase {
    func testGeometryAndTurnDirection() {
        let route = Fixture.route()
        XCTAssertEqual(route.geometry.length, 3000, accuracy: 2)
        XCTAssertEqual(route.geometry.turnAngle(at: 2000), 90, accuracy: 3)
        XCTAssertEqual(route.steps[0].turn, .right)
        XCTAssertEqual(Turn(angle: -90), .left)
        XCTAssertEqual(Turn(angle: 175), .uTurn)

        // 跨越 20 公尺寬分隔島的迴轉。
        let divided = RouteGeometry(coordinates: [
            Fixture.origin,
            Fixture.point(north: 500, east: 0),
            Fixture.point(north: 500, east: -20),
            Fixture.point(north: 0, east: -20),
        ])
        XCTAssertEqual(Turn(geometry: divided, at: 500), .uTurn)
        XCTAssertEqual(Turn(geometry: Fixture.route().geometry, at: 2000, instruction: "在忠孝路迴轉"), .uTurn)
    }

    func testProgressAndRemainingTime() {
        var tracker = NavigationTracker(route: Fixture.route())
        _ = tracker.update(Fixture.fix(north: 900, east: 8))
        _ = tracker.update(Fixture.fix(north: 1500, east: 8))
        XCTAssertEqual(tracker.guidance.instruction, "右轉")
        XCTAssertEqual(tracker.guidance.distanceToManeuver, 500, accuracy: 3)
        XCTAssertEqual(tracker.guidance.remainingDistance, 1500, accuracy: 3)
        XCTAssertEqual(tracker.guidance.remainingTime, 150, accuracy: 1)

        _ = tracker.update(Fixture.fix(north: 2000, east: 100))
        XCTAssertEqual(tracker.guidance.turn, .arrive)
    }

    func testCityPromptsPlayOnceEach() {
        XCTAssertEqual(announcements(speed: 10), ["300 公尺後，右轉", "右轉"])
    }

    func testHighwayAddsEarlyPrompt() {
        XCTAssertEqual(announcements(speed: 25), ["1 公里後，右轉", "300 公尺後，右轉", "右轉"])
    }

    private func announcements(speed: Double) -> [String] {
        var tracker = NavigationTracker(route: Fixture.route())
        return stride(from: 0.0, to: 2000, by: 10).compactMap { north in
            guard case .announce(let text)? = tracker.update(Fixture.fix(north: north, east: 0, speed: speed)) else {
                return nil
            }
            return text
        }
    }

    func testForkIsAnnouncedEarlyWithSide() {
        var tracker = NavigationTracker(route: Fixture.route())
        tracker.forks = [RoadFork(position: 1500, side: .left, destination: "桃園")]
        XCTAssertEqual(tracker.guidance.turn, .keepLeft)
        var spoken: [String] = []
        for north in stride(from: 0.0, to: 1500, by: 10) {
            if case .announce(let text)? = tracker.update(Fixture.fix(north: north, east: 0, speed: 25)) { spoken.append(text) }
        }
        XCTAssertEqual(spoken, [
            "1.5 公里後，叉路靠左，往桃園", "1 公里後，叉路靠左，往桃園",
            "450 公尺後，叉路靠左，往桃園", "叉路靠左，往桃園",
        ])
        _ = tracker.update(Fixture.fix(north: 1510, east: 0))
        XCTAssertEqual(tracker.guidance.instruction, "右轉")
    }

    func testConsecutiveForksAreAnnouncedTogether() {
        var tracker = NavigationTracker(route: Fixture.route())
        tracker.forks = [RoadFork(position: 1000, side: .right), RoadFork(position: 1300, side: .left)]
        XCTAssertEqual(
            tracker.update(Fixture.fix(north: 705, east: 0)), .announce("300 公尺後，叉路靠右，接著叉路靠左")
        )
    }

    func testForksCompleteExistingSteps() {
        func merged(_ instruction: String, _ turn: Turn, _ side: RoadFork.Side) -> [RouteStep] {
            [RouteStep(instruction: instruction, position: 1000, turn: turn)]
                .merging([RoadFork(position: 960, side: side)])
        }
        XCTAssertEqual(
            merged("從 25 出口離開", .straight, .right),
            [RouteStep(instruction: "靠右，從 25 出口離開", position: 960, turn: .keepRight)]
        )
        // 指示已說明方向時不重複；兩邊說法不同時以指示為準。
        XCTAssertEqual(merged("Keep right toward Taipei", .keepRight, .right).first?.instruction, "Keep right toward Taipei")
        XCTAssertEqual(merged("Keep right toward Taipei", .keepRight, .left).first?.turn, .keepRight)
        // 路口前的分岔屬於那個右轉。
        XCTAssertEqual(merged("右轉", .right, .right).count, 1)

        let geometry = Fixture.route().geometry
        XCTAssertEqual(Turn(geometry: geometry, at: 500, instruction: "靠左行駛，往桃園"), .keepLeft)
        XCTAssertEqual(Turn(geometry: geometry, at: 500, instruction: "Keep right toward Taipei"), .keepRight)
        XCTAssertEqual(Turn(geometry: geometry, at: 500, instruction: "直行"), .straight)
    }

    func testInstructionsAreSplitForGlancing() {
        func parts(_ text: String) -> [String?] {
            let result = InstructionText(text)
            return [result.action, result.road, result.toward]
        }
        XCTAssertEqual(parts("稍向右轉上國1 南下，朝桃園前進"), ["稍向右轉", "國1 南下", "桃園"])
        XCTAssertEqual(parts("靠左行駛上國1，朝桃園前進"), ["靠左", "國1", "桃園"])
        XCTAssertEqual(parts("靠右，從25號出口下交流道，進入重慶北路"), ["靠右 25號出口", "重慶北路", nil])
        XCTAssertEqual(parts("右轉進入重慶北路四段，朝社子、三重前進"), ["右轉", "重慶北路四段", "社子、三重"])
        XCTAssertEqual(parts("靠右行駛，朝台北市區前進"), ["靠右", nil, "台北市區"])
        XCTAssertEqual(parts("叉路靠左，往桃園"), ["叉路靠左", nil, "桃園"])
        XCTAssertEqual(parts("在忠孝路迴轉"), ["在忠孝路迴轉", nil, nil])
        XCTAssertEqual(parts("Keep right toward Taipei"), ["Keep right toward Taipei", nil, nil])
        XCTAssertEqual(InstructionText("靠右行駛，朝台北市區前進").short, "靠右 往 台北市區")
        XCTAssertEqual(InstructionText.cleaned("稍向右轉上國1 南S.，朝桃園前進"), "稍向右轉上國1 南下，朝桃園前進")
    }

    func testArrowPointsAlongTheTurn() {
        let geometry = Fixture.route().geometry
        let lines = ManeuverArrow.lines(on: geometry, at: 2000)
        XCTAssertEqual(lines.count, 2)
        // 箭身先往北、右轉後往東，箭尖在轉彎後。
        XCTAssertEqual(lines[0].count, 3)
        XCTAssertLessThan(lines[0].last!.distance(to: Fixture.point(north: 2000, east: 35)), 1)
        XCTAssertTrue(lines[1].allSatisfy { $0.longitude <= lines[1][1].longitude })
        XCTAssertTrue(ManeuverArrow.lines(on: geometry, at: geometry.length).isEmpty)

        var tracker = NavigationTracker(route: Fixture.route())
        XCTAssertEqual(tracker.guidance.maneuverPosition, 2000)
        _ = tracker.update(Fixture.fix(north: 2000, east: 100))
        XCTAssertNil(tracker.guidance.maneuverPosition)
    }

    func testLaneHints() {
        func hint(_ text: String, _ turn: Turn) -> String? {
            LaneHint(RoadLane.parse(text), for: turn)?.lanes
                .map { ($0.isRecommended ? "*" : "") + $0.direction }.joined(separator: "|")
        }
        XCTAssertEqual(hint("left|through|through;right", .right), "left|through|*right")
        XCTAssertEqual(hint("||slight_right", .keepRight), "through|through|*slight_right")
        XCTAssertEqual(hint("through|through|slight_right", .keepLeft), "*through|*through|slight_right")
        // 每個車道都能走，或沒有合適的車道時不提示。
        XCTAssertNil(hint("through|through", .keepLeft))
        XCTAssertNil(hint("through|through", .right))
        XCTAssertNil(hint("through", .right))
    }

    func testLongStretchIsAnnouncedAfterTurning() {
        let geometry = RouteGeometry(coordinates: [
            Fixture.origin, Fixture.point(north: 500, east: 0), Fixture.point(north: 500, east: 5000),
        ])
        let route = RoutePlan(name: "", travelTime: 300, hasTolls: false, geometry: geometry, steps: [
            RouteStep(instruction: "右轉", position: 500, turn: .right),
            RouteStep(instruction: "目的地在你的右邊", position: geometry.length, turn: .arrive),
        ])
        var tracker = NavigationTracker(route: route)
        XCTAssertEqual(tracker.destinationSide, "右邊")
        XCTAssertEqual(tracker.update(Fixture.fix(north: 480, east: 0)), .announce("右轉"))
        XCTAssertEqual(tracker.update(Fixture.fix(north: 500, east: 100)), .announce("沿目前道路行駛 4.9 公里"))
        XCTAssertNil(tracker.update(Fixture.fix(north: 500, east: 110)))
    }

    func testSpokenRoadNamesAndZoom() {
        XCTAssertEqual(SpokenText.string("靠左行駛上國1，朝桃園前進"), "靠左行駛上國道一號，朝桃園前進")
        XCTAssertEqual(SpokenText.string("國中路右轉"), "國中路右轉")
        XCTAssertEqual(DrivingZoom.scale(speed: 10, distanceToTurn: nil), 1)
        XCTAssertGreaterThan(DrivingZoom.scale(speed: 30, distanceToTurn: nil), 1.8)
        XCTAssertEqual(DrivingZoom.scale(speed: 30, distanceToTurn: 40), 1)
        XCTAssertEqual(DrivingZoom.scale(speed: 10, distanceToTurn: 90), 125.0 / 95, accuracy: 0.001)
        XCTAssertEqual(DrivingZoom.scale(speed: 10, distanceToTurn: 450), 1)
        XCTAssertEqual(DrivingZoom.pitch(distanceToTurn: nil), 45)
        XCTAssertEqual(DrivingZoom.pitch(distanceToTurn: 100), 25)
    }

    func testOffRouteNeedsConsecutiveFixes() {
        var tracker = NavigationTracker(route: Fixture.route())
        XCTAssertNil(tracker.update(Fixture.fix(north: 500, east: 0)))
        XCTAssertNil(tracker.update(Fixture.fix(north: 510, east: 80)))
        XCTAssertNil(tracker.update(Fixture.fix(north: 520, east: 80)))
        // 單次漂移後回到路線，計數歸零。
        XCTAssertNil(tracker.update(Fixture.fix(north: 530, east: 0)))
        XCTAssertNil(tracker.update(Fixture.fix(north: 540, east: 80)))
        XCTAssertNil(tracker.update(Fixture.fix(north: 550, east: 80)))
        XCTAssertEqual(tracker.update(Fixture.fix(north: 560, east: 80)), .offRoute)
    }

    func testDrivingBackwardsIsOffRoute() {
        var tracker = NavigationTracker(route: Fixture.route())
        _ = tracker.update(Fixture.fix(north: 900, east: 0))
        var events: [NavigationTracker.Event] = []
        for north in stride(from: 890.0, to: 700, by: -10) {
            if let event = tracker.update(Fixture.fix(north: north, east: 0)) { events.append(event) }
        }
        XCTAssertTrue(events.contains(.offRoute))
    }

    func testStartingInParkingLotIsNotOffRoute() {
        var tracker = NavigationTracker(route: Fixture.route())
        for _ in 0..<5 {
            XCTAssertNil(tracker.update(Fixture.fix(north: 0, east: -100)))
        }
    }

    func testPoorAccuracyIsIgnored() {
        var tracker = NavigationTracker(route: Fixture.route())
        for _ in 0..<5 {
            XCTAssertNil(tracker.update(Fixture.fix(north: 500, east: 900, accuracy: 400)))
        }
        XCTAssertEqual(tracker.progress, 0)
    }

    func testArrivalIsPromptedOnceBeforehand() {
        var tracker = NavigationTracker(route: Fixture.route())
        var spoken: [String] = []
        for east in stride(from: 100.0, through: 965, by: 5) {
            if case .announce(let text)? = tracker.update(Fixture.fix(north: 2000, east: east)) { spoken.append(text) }
        }
        XCTAssertEqual(spoken, ["300 公尺後，抵達"])
    }

    func testCloseTurnsAreAnnouncedTogether() {
        let geometry = Fixture.route().geometry
        let route = RoutePlan(name: "", travelTime: 300, hasTolls: false, geometry: geometry, steps: [
            RouteStep(instruction: "右轉", position: 2000, turn: .right),
            RouteStep(instruction: "左轉", position: 2100, turn: .left),
            RouteStep(instruction: "抵達", position: geometry.length, turn: .arrive),
        ])
        var tracker = NavigationTracker(route: route)
        XCTAssertEqual(tracker.update(Fixture.fix(north: 1980, east: 0)), .announce("右轉，然後左轉"))
        XCTAssertEqual(tracker.guidance.followUp?.turn, .left)
        _ = tracker.update(Fixture.fix(north: 2000, east: 50))
        XCTAssertNil(tracker.guidance.followUp)
    }

    func testLongRouteMatchesInsideWindow() {
        let geometry = RouteGeometry(coordinates: (0...20_000).map { Fixture.point(north: Double($0) * 10, east: 0) })
        let match = geometry.match(Fixture.point(north: 150_004, east: 3), in: 149_950...151_000, near: 150_000)
        XCTAssertEqual(match?.distance ?? 0, 150_004, accuracy: 5)
        XCTAssertEqual(match?.offset ?? 99, 3, accuracy: 1)
        XCTAssertEqual([1.0, 2, 2, 3].firstIndex(above: 2), 3)
        XCTAssertEqual([1.0].firstIndex(above: 1), 1)
    }

    func testArrival() {
        var tracker = NavigationTracker(route: Fixture.route())
        _ = tracker.update(Fixture.fix(north: 2000, east: 900))
        XCTAssertEqual(tracker.update(Fixture.fix(north: 2000, east: 980)), .arrived)
    }

    func testOutAndBackRouteKeepsProgress() {
        let geometry = RouteGeometry(coordinates: [
            Fixture.origin, Fixture.point(north: 400, east: 0), Fixture.origin,
        ])
        XCTAssertEqual(
            geometry.match(Fixture.point(north: 100, east: 0), in: 0...800, near: 690)?.distance ?? 0,
            700,
            accuracy: 2
        )
    }
}
