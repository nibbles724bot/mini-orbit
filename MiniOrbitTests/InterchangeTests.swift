import MapKit
import SwiftUI
import XCTest
@testable import MiniOrbit

/// 以真實路線與道路資料走過臺北交流道（國道一號與重慶北路交會處），
/// 高架國道、匝道與平面道路在此重疊。線上服務無法使用時略過。
@MainActor
final class InterchangeTests: XCTestCase {
    private static let interchange = CLLocationCoordinate2D(latitude: 25.0775, longitude: 121.5131)
    private static let datong = CLLocationCoordinate2D(latitude: 25.0640, longitude: 121.5136)
    private static let shezi = CLLocationCoordinate2D(latitude: 25.0868, longitude: 121.5115)
    private static let linkou = CLLocationCoordinate2D(latitude: 25.0700, longitude: 121.3700)

    private let location = LocationEngine()
    private let voice = FakeVoice()

    func testPassingUnderTheFreeway() async throws {
        let drive = try await drive(from: Self.datong, to: Self.shezi, as: "穿越")
        // 走平面道路時，不能顯示上方國道的速限。
        XCTAssertTrue(drive.limits.allSatisfy { $0 <= 60 }, "\(drive.limits)")
    }

    func testEnteringTheFreeway() async throws {
        let drive = try await drive(from: Self.datong, to: Self.linkou, as: "上國道")
        XCTAssertTrue(drive.limits.contains { $0 >= 80 }, "\(drive.limits)")
    }

    func testLeavingTheFreeway() async throws {
        _ = try await drive(from: Self.linkou, to: Self.datong, as: "下國道")
    }

    private func drive(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        as name: String
    ) async throws -> (limits: [Int], spoken: [String]) {
        guard let plan = try? await RoutingEngine().routes(from: start, to: end).first else {
            throw XCTSkip("路線服務無法使用")
        }
        let geometry = plan.geometry
        let crossing = try XCTUnwrap(geometry.match(Self.interchange, in: 0...geometry.length, near: 0))
        log(name, "全長 \(Int(geometry.length))，交流道 \(Int(crossing.distance))，偏移 \(Int(crossing.offset))")
        for step in plan.steps { log(name, "步驟 \(Int(step.position)) \(step.turn) \(step.instruction)") }

        // 只走交流道前後各 2 公里，前段直接略過。
        let from = max(crossing.distance - 2000, 0)
        let until = min(crossing.distance + 2000, geometry.length)
        let road = RoadGuide(provider: OverpassClient(), cameras: SpeedCameraStore())
        let session = NavigationSession(
            location: location, router: FakeRouter([[plan]]), voice: voice, road: road
        )
        let map = MapModel()
        let window = try show(map: map, session: session)
        defer { window.isHidden = true }

        let base = Date.now
        func publish(_ distance: Double, _ time: TimeInterval) {
            guard let here = geometry.coordinate(at: distance), let ahead = geometry.coordinate(at: distance + 10) else { return }
            location.publish(CLLocation(
                coordinate: here, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: -1,
                course: here.bearing(to: ahead), speed: 12, timestamp: base.addingTimeInterval(time)
            ))
        }

        publish(from, 0)
        session.plan(to: Place(name: name, address: "", coordinate: end))
        for _ in 0..<100 where session.phase != .preview { try await Task.sleep(for: .milliseconds(20)) }
        session.start(simulated: false)
        publish(from, 1)
        for _ in 0..<400 where road.limit == nil && road.signals.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        defer { session.stop() }
        guard road.limit != nil || !road.signals.isEmpty else { throw XCTSkip("道路資料無法使用") }

        log(name, "紅綠燈 \(road.signals.map { Int($0.position) })")
        log(name, "測速 \(road.cameras.map { "\(Int($0.position)) \($0.camera.limit ?? 0) \($0.camera.address)" })")

        var limits: [Int] = []
        var shown = ""
        var spoken = voice.spoken.count
        var hasSaved = false
        for (index, distance) in stride(from: from, to: until, by: 12).enumerated() {
            publish(distance, Double(index) + 2)
            XCTAssertEqual(session.phase, .navigating, "\(name) \(Int(distance))")
            if let limit = road.limit { limits.append(limit) }
            let state = "速限 \(road.limit.map(String.init) ?? "無")\(road.isLimitEstimated ? " 推定" : "")\(road.isStacked ? " 分不清上下層" : "")"
            if state != shown {
                shown = state
                log(name, "\(Int(distance)) \(state)")
            }
            for text in voice.spoken.dropFirst(spoken) { log(name, "\(Int(distance)) 語音：\(text)") }
            spoken = voice.spoken.count
            if !hasSaved, distance >= crossing.distance - 250 {
                hasSaved = true
                // 等地圖圖磚載入。
                try await Task.sleep(for: .seconds(6))
                try window.save(as: "interchange-\(["穿越": "under", "上國道": "enter", "下國道": "leave"][name] ?? "")")
            }
        }
        return (limits, voice.spoken)
    }

    private func show(map: MapModel, session: NavigationSession) throws -> UIWindow {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: MapScreen(
            map: map,
            location: location,
            search: SearchModel(),
            navigation: session,
            favorites: FavoritesStore(defaults: Fixture.defaults()),
            appearance: .constant(.system)
        ))
        window.makeKeyAndVisible()
        return window
    }

    private func log(_ name: String, _ text: String) {
        print("CROSS \(name) \(text)")
    }
}
