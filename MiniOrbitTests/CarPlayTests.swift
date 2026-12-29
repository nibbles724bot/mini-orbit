import CarPlay
import MapKit
import XCTest
@testable import MiniOrbit

@MainActor
final class CarPlayTests: XCTestCase {
    private let location = LocationEngine()
    private let place = Place(name: "終點", address: "", coordinate: Fixture.point(north: 2000, east: 1000))

    func testSceneConfigurationPointsToDelegate() throws {
        let manifest = try XCTUnwrap(
            Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") as? [String: Any]
        )
        let scenes = try XCTUnwrap(manifest["UISceneConfigurations"] as? [String: [[String: String]]])
        let carPlay = try XCTUnwrap(scenes["CPTemplateApplicationSceneSessionRoleApplication"]?.first)
        let name = try XCTUnwrap(carPlay["UISceneDelegateClassName"])
        XCTAssertTrue(NSClassFromString(name) is CPTemplateApplicationSceneDelegate.Type)
    }

    func testGuidanceFollowsNavigation() async throws {
        let replacement = Fixture.route()
        let navigation = NavigationSession(
            location: location,
            router: FakeRouter([[Fixture.route(), Fixture.route()], [replacement]]),
            voice: FakeVoice()
        )
        let template = CPMapTemplate()
        let manager = CarPlayNavigationManager(template: template, navigation: navigation)

        location.publish(Fixture.fix(north: 0, east: 0))
        navigation.plan(to: place)
        try await wait { navigation.phase == .preview }
        manager.update()
        XCTAssertNil(manager.session)

        navigation.start(simulated: false)
        manager.update()
        let first = try XCTUnwrap(manager.session)
        XCTAssertEqual(first.trip.destination.name, "終點")
        XCTAssertEqual(manager.maneuver?.instructionVariants, ["右轉"])

        // 同一個轉彎只更新距離，不重建。
        let turn = manager.maneuver
        drive(north: 1000, east: 0, time: 1)
        manager.update()
        XCTAssertTrue(manager.maneuver === turn)

        drive(north: 2000, east: 100, time: 2)
        manager.update()
        XCTAssertEqual(manager.maneuver?.instructionVariants, ["抵達"])

        // 偏航後以新路線接續。
        for time in 3...5 { drive(north: 1500, east: 500, time: Double(time)) }
        XCTAssertEqual(navigation.phase, .rerouting)
        manager.update()
        try await wait { navigation.phase == .navigating }
        manager.update()
        XCTAssertNotNil(manager.session)
        XCTAssertFalse(manager.session === first)
        XCTAssertEqual(navigation.selectedRouteID, replacement.id)

        navigation.stop()
        manager.update()
        XCTAssertNil(manager.session)
    }

    func testLanesAndSignalNumber() async throws {
        let way = RoadWay(
            nodes: [1, 2, 3],
            coordinates: [0, 1700, 2000].map { Fixture.point(north: $0, east: 0) },
            forwardLimit: 50, backwardLimit: 50, isOneway: false, layer: 0,
            forwardLanes: RoadLane.parse("left|through|through|right")
        )
        let network = RoadNetwork(ways: [way], signals: [
            2: Fixture.point(north: 1700, east: 0), 3: Fixture.point(north: 2000, east: 0),
        ])
        let navigation = NavigationSession(
            location: location,
            router: FakeRouter([[Fixture.route()]]),
            voice: FakeVoice(),
            road: RoadGuide(provider: FixedRoads(result: network), cameras: FakeCameras(items: []))
        )
        let controller = CarPlayMapController(interface: nil, navigation: navigation, location: location, favorites: FavoritesStore(defaults: Fixture.defaults()))
        let manager = CarPlayNavigationManager(template: controller.template, navigation: navigation)
        location.publish(Fixture.fix(north: 0, east: 0))
        navigation.plan(to: place)
        try await wait { navigation.phase == .preview }
        navigation.start(simulated: false)
        manager.update()
        XCTAssertNil(manager.laneManeuver)
        try await wait { navigation.road.limit != nil }

        drive(north: 1500, east: 0, time: 1)
        manager.update()
        XCTAssertEqual(manager.maneuver?.instructionVariants, ["在第 2 個紅綠燈，右轉", "右轉"])
        let lanes = try XCTUnwrap(manager.laneManeuver)
        XCTAssertTrue(manager.session?.upcomingManeuvers.dropFirst().first === lanes)
        XCTAssertTrue(lanes.instructionVariants.isEmpty)
        XCTAssertEqual(lanes.symbolSet?.darkContentImage.size, LaneImage.size)

        drive(north: 1750, east: 0, time: 2)
        manager.update()
        XCTAssertEqual(manager.maneuver?.instructionVariants.first, "在第 1 個紅綠燈，右轉")

        // 過了路口就收起。
        drive(north: 2000, east: 100, time: 3)
        manager.update()
        XCTAssertNil(manager.laneManeuver)
        XCTAssertEqual(manager.session?.upcomingManeuvers.count, 1)
        navigation.stop()
    }

    func testControllerShowsLanesAsSymbolOnly() throws {
        // 委派方法是選用的，名稱寫錯時系統不會呼叫，也不會報錯。
        XCTAssertTrue(CarPlayMapController.instancesRespond(to: #selector(CPMapTemplateDelegate.mapTemplate(_:displayStyleFor:))))
        let hints = [("left|through|through|right", Turn.right), ("through|through|slight_right|slight_right", .slightRight), ("left|left|through|through|through|through|right", .left)]
        let images = try hints.map { LaneImage.draw(try XCTUnwrap(LaneHint(RoadLane.parse($0.0), for: $0.1))) }
        let canvas = CGRect(x: 0, y: 0, width: 140, height: 90)
        try UIGraphicsImageRenderer(bounds: canvas).image { context in
            UIColor(red: 0.16, green: 0.36, blue: 0.35, alpha: 1).setFill()
            context.fill(canvas)
            for (index, image) in images.enumerated() { image.draw(at: CGPoint(x: 10, y: 8 + 28 * index)) }
        }.save(as: "carplay-lanes")
    }

    func testControllerMirrorsPhoneState() async throws {
        let navigation = NavigationSession(
            location: location,
            router: FakeRouter([[Fixture.route()]]),
            voice: FakeVoice()
        )
        let controller = CarPlayMapController(interface: nil, navigation: navigation, location: location, favorites: FavoritesStore(defaults: Fixture.defaults()))
        controller.start()
        XCTAssertEqual(controller.template.leadingNavigationBarButtons.first?.title, "搜尋")
        XCTAssertEqual(controller.template.mapButtons.count, 4)

        // 從手機端開始導航，車機應自動跟上。
        location.publish(Fixture.fix(north: 0, east: 0))
        navigation.plan(to: place)
        try await wait { navigation.phase == .preview }
        navigation.start(simulated: false)
        try await wait { controller.template.leadingNavigationBarButtons.first?.title == "結束" }
        navigation.isMuted = true
        try await wait { controller.template.trailingNavigationBarButtons.first?.title == "開啟語音" }
        navigation.stop()
        try await wait { controller.template.leadingNavigationBarButtons.first?.title == "搜尋" }
        controller.stop()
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
}
