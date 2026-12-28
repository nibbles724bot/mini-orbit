import MapKit
import SwiftUI
import XCTest
@testable import MiniOrbit

/// 在真實視窗中跑完整畫面，確認地圖圖層與狀態一致，並輸出截圖。
@MainActor
final class ScreenTests: XCTestCase {
    func testPreviewThenSimulatedDrive() async throws {
        let map = MapModel()
        let location = LocationEngine()
        let navigation = NavigationSession(
            location: location,
            router: FakeRouter([[Fixture.route(), Fixture.route()]]),
            voice: FakeVoice(),
            road: Self.road()
        )
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: MapScreen(
            map: map,
            location: location,
            search: SearchModel(),
            navigation: navigation,
            favorites: FavoritesStore(defaults: Fixture.defaults()),
            appearance: .constant(.system)
        ).tint(Theme.accent))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await Task.sleep(for: .seconds(1))
        let mapView = try XCTUnwrap(window.firstDescendant(of: MKMapView.self))

        location.publish(Fixture.fix(north: 0, east: 0))
        navigation.plan(to: Place(name: "測試終點", address: "", coordinate: Fixture.point(north: 2000, east: 1000)))
        try await Task.sleep(for: .seconds(3))
        XCTAssertEqual(navigation.phase, .preview)
        XCTAssertEqual(mapView.overlays.count, 2)
        try save(window, as: "preview")

        navigation.start(simulated: true)
        try await Task.sleep(for: .seconds(5))
        XCTAssertEqual(navigation.phase, .navigating)
        XCTAssertEqual(mapView.overlays.count, 1)
        XCTAssertFalse(mapView.showsUserLocation)
        XCTAssertEqual(map.tracking, .heading)
        XCTAssertEqual(map.dimension, .tilted)
        XCTAssertEqual(navigation.road.limit, 30)
        XCTAssertEqual(navigation.road.signals.count, 1)
        XCTAssertEqual(navigation.road.cameras.count, 1)
        let vehicle = try XCTUnwrap(location.current?.coordinate)
        XCTAssertLessThan(mapView.camera.centerCoordinate.distance(to: vehicle), 60)
        XCTAssertGreaterThan(mapView.camera.pitch, 30)
        try save(window, as: "driving")

        let theme = AppSettings.shared.theme
        defer { AppSettings.shared.theme = theme }
        AppSettings.shared.theme = .sport
        try await Task.sleep(for: .seconds(2))
        let line = try XCTUnwrap(mapView.overlays.first)
        let renderer = try XCTUnwrap(mapView.renderer(for: line) as? MKPolylineRenderer)
        XCTAssertEqual(renderer.strokeColor, Palette.sport.route)
        try save(window, as: "driving-sport")

        window.traitOverrides.verticalSizeClass = .compact
        window.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
        try await Task.sleep(for: .seconds(1))
        try save(window, as: "driving-landscape")

        navigation.stop()
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(mapView.showsUserLocation)
        XCTAssertTrue(mapView.overlays.isEmpty)
    }

    /// 讓截圖包含速限、紅綠燈與測速照相。
    private static func road() -> RoadGuide {
        let way = RoadWay(
            nodes: [1, 2, 3],
            coordinates: [0, 350, 2000].map { Fixture.point(north: $0, east: 0) },
            forwardLimit: 30, backwardLimit: 30, isOneway: false, layer: 0
        )
        let point = Fixture.point(north: 450, east: 8)
        let camera = SpeedCamera(
            latitude: point.latitude, longitude: point.longitude, address: "", limit: 30,
            heading: nil, isTrunkRoad: false, isAverage: false, isElevated: false
        )
        return RoadGuide(
            provider: FixedRoads(result: RoadNetwork(ways: [way], signals: [2: Fixture.point(north: 350, east: 0)])),
            cameras: FakeCameras(items: [camera])
        )
    }

    private func save(_ window: UIWindow, as name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let folder = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
    }
}

private extension UIView {
    func firstDescendant<T: UIView>(of type: T.Type) -> T? {
        if let match = self as? T { return match }
        for subview in subviews {
            if let match = subview.firstDescendant(of: type) { return match }
        }
        return nil
    }
}
