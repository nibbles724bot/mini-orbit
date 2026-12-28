import CoreLocation
import XCTest
@testable import MiniOrbit

@MainActor
final class PersonalizationTests: XCTestCase {
    private let destination = Place(name: "公司", address: "某路 1 號", coordinate: Fixture.point(north: 2000, east: 1000))

    func testFavoritesSurviveRelaunch() throws {
        let defaults = Fixture.defaults()
        let store = FavoritesStore(defaults: defaults)
        store.toggle(destination)
        store.add(Fixture.route(), to: destination)
        store.add(Fixture.route(), to: destination)
        XCTAssertEqual(store.routes.count, 1)
        store.rename(try XCTUnwrap(store.places.first?.id), to: "  辦公室 ")

        let reloaded = FavoritesStore(defaults: defaults)
        XCTAssertEqual(reloaded.places.map(\.name), ["辦公室"])
        XCTAssertTrue(reloaded.isSaved(destination))
        let plan = try XCTUnwrap(reloaded.routes.first).plan
        XCTAssertEqual(plan.geometry.length, Fixture.route().geometry.length, accuracy: 0.1)
        XCTAssertEqual(plan.steps, Fixture.route().steps)

        reloaded.toggle(destination)
        XCTAssertFalse(reloaded.isSaved(destination))
        reloaded.removeRoutes(at: [0])
        XCTAssertTrue(FavoritesStore(defaults: defaults).routes.isEmpty)
    }

    func testRecentDestinations() {
        let defaults = Fixture.defaults()
        let store = FavoritesStore(defaults: defaults)
        for index in 0..<12 {
            store.addRecent(Place(name: "\(index)", address: "", coordinate: Fixture.point(north: Double(index) * 100, east: 0)))
        }
        // 再去一次會移到最前面，不重複。
        store.addRecent(Place(name: "5", address: "", coordinate: Fixture.point(north: 500, east: 0)))
        let names = FavoritesStore(defaults: defaults).recents.map(\.name)
        XCTAssertEqual(names, ["5", "11", "10", "9", "8", "7", "6", "4", "3", "2"])
        store.toggle(store.recents[0].place)
        XCTAssertEqual(store.unsavedRecents.count, 9)
        store.clearRecents()
        XCTAssertTrue(FavoritesStore(defaults: defaults).recents.isEmpty)
    }

    func testUnreadableFavoritesAreKept() {
        let defaults = Fixture.defaults()
        let damaged = Data("damaged".utf8)
        defaults.set(damaged, forKey: "favoritePlaces")
        let store = FavoritesStore(defaults: defaults)
        XCTAssertTrue(store.places.isEmpty)
        store.toggle(destination)
        XCTAssertEqual(defaults.data(forKey: "favoritePlaces.unreadable"), damaged)
    }

    func testSettingsPersistAndKeepOneField() {
        let defaults = Fixture.defaults()
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.tripFields, [.arrival, .time, .distance])
        settings.theme = .sport
        settings.avoidsTolls = true
        settings.isMuted = true
        settings.setField(.speed, visible: true)
        settings.setField(.arrival, visible: false)

        let reloaded = AppSettings(defaults: defaults)
        XCTAssertEqual(reloaded.theme, .sport)
        XCTAssertTrue(reloaded.avoidsTolls)
        XCTAssertFalse(reloaded.avoidsHighways)
        XCTAssertTrue(reloaded.isMuted)
        XCTAssertEqual(reloaded.tripFields, [.time, .distance, .speed])
        TripField.allCases.forEach { reloaded.setField($0, visible: false) }
        XCTAssertEqual(reloaded.tripFields.count, 1)
    }

    func testSavedRouteIsReusedOnlyNearby() async throws {
        let location = LocationEngine()
        let router = FakeRouter([[Fixture.route()]])
        let navigation = NavigationSession(location: location, router: router, voice: FakeVoice())
        let saved = SavedRoute(Fixture.route(), to: destination).plan

        location.publish(Fixture.fix(north: 500, east: 60))
        navigation.plan(using: saved, to: destination)
        XCTAssertEqual(navigation.phase, .preview)
        XCTAssertEqual(navigation.selectedRouteID, saved.id)
        XCTAssertTrue(router.origins.isEmpty)

        location.publish(Fixture.fix(north: 500, east: -5000))
        navigation.plan(using: saved, to: destination)
        for _ in 0..<200 where navigation.phase != .preview { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(router.origins.count, 1)
        XCTAssertNotEqual(navigation.selectedRouteID, saved.id)
        XCTAssertNotNil(navigation.message)
    }

    func testRoundLayoutKeepsCornersInsideCircle() {
        let padding = MapLayout.roundCar(size: CGSize(width: 400, height: 400)).fitPadding
        let x = 200 - padding.left, y = 200 - padding.top
        XCTAssertEqual((x * x + y * y).squareRoot(), 200, accuracy: 0.01)
    }

    func testSpeedText() {
        XCTAssertEqual(SpeedText.string(metersPerSecond: 13.9), "50 km/h")
        XCTAssertEqual(SpeedText.string(metersPerSecond: -1), "-- km/h")
    }
}
