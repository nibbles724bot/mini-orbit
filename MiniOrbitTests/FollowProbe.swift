import MapKit
import SwiftUI
import XCTest
@testable import MiniOrbit

/// 暫時的檢查：重複開始導航並立刻連續更新位置，看視角會不會跑掉或地圖空白。
@MainActor
final class FollowProbe: XCTestCase {
    func testRepeatedStarts() async throws {
        for round in 0..<8 {
            let location = LocationEngine()
            let map = MapModel()
            let session = NavigationSession(
                location: location, router: FakeRouter([[Fixture.route()]]), voice: FakeVoice(),
                road: RoadGuide(provider: FixedRoads(result: RoadNetwork()), cameras: FakeCameras(items: []))
            )
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: MapScreen(
                map: map, location: location, search: SearchModel(), navigation: session,
                favorites: FavoritesStore(defaults: Fixture.defaults()), appearance: .constant(.system)
            ))
            window.makeKeyAndVisible()
            location.publish(Fixture.fix(north: 0, east: 0))
            session.plan(to: Place(name: "測試", address: "", coordinate: Fixture.point(north: 2000, east: 1000)))
            for _ in 0..<100 where session.phase != .preview { try await Task.sleep(for: .milliseconds(20)) }
            session.start(simulated: false)
            // 後半數輪先停一下，對照開始後立刻更新的情況。
            if round >= 4 { try await Task.sleep(for: .seconds(1)) }
            for step in 1...25 { location.publish(Fixture.fix(north: Double(step) * 12, east: 0, time: Double(step))) }
            let view = try XCTUnwrap(window.firstDescendant(of: MKMapView.self))
            let vehicle = try XCTUnwrap(location.current?.coordinate)
            for wait in [3, 6] {
                try await Task.sleep(for: .seconds(3))
                print("CROSS PROBE \(round) \(wait)秒 \(view.followState(of: vehicle))")
                try window.save(as: "probe-\(round)-\(wait)")
            }
            session.stop()
            window.isHidden = true
        }
    }
}
