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
    private static let dalongdong = CLLocationCoordinate2D(latitude: 25.0715, longitude: 121.5138)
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
        let drive = try await drive(from: Self.dalongdong, to: Self.linkou, as: "上國道")
        // 往林口是南下，不該提醒北向的測速照相。
        XCTAssertFalse(drive.cameras.contains { $0.contains("北向") }, "\(drive.cameras)")
        XCTAssertTrue(drive.limits.contains { $0 >= 80 }, "\(drive.limits)")
    }

    func testLeavingTheFreeway() async throws {
        let drive = try await drive(from: Self.linkou, to: Self.datong, as: "下國道")
        XCTAssertFalse(drive.cameras.contains { $0.contains("南向") }, "\(drive.cameras)")
        XCTAssertTrue(drive.limits.last.map { $0 <= 60 } ?? false, "\(drive.limits)")
    }

    private func drive(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        as name: String
    ) async throws -> (limits: [Int], cameras: [String]) {
        guard let plan = try? await RoutingEngine().routes(from: start, to: end).first else {
            throw XCTSkip("路線服務無法使用")
        }
        let geometry = plan.geometry
        let crossing = try XCTUnwrap(geometry.match(Self.interchange, in: 0...geometry.length, near: 0))
        log(name, "全長 \(Int(geometry.length))，交流道 \(Int(crossing.distance))，偏移 \(Int(crossing.offset))")
        for step in plan.steps { log(name, "步驟 \(Int(step.position)) \(step.turn) \(step.instruction)") }

        // 只走交流道前後各 2 公里，前段直接略過。
        let from = max(crossing.distance - 2000, 0)
        let until = min(crossing.distance + 2000, geometry.length - 50)
        let source = RecordingRoads()
        let road = RoadGuide(provider: source, cameras: SpeedCameraStore())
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

        for fork in road.forks { log(name, "叉路 \(Int(fork.position)) \(fork.side) \(fork.destination ?? "")") }
        // 上下交流道至少會經過一個叉路。
        if name != "穿越" { XCTAssertFalse(road.forks.isEmpty, name) }

        var limits: [Int] = []
        var shown = ""
        var spoken = voice.spoken.count
        var hasSaved = false
        for (index, distance) in stride(from: from, to: until, by: 12).enumerated() {
            publish(distance, Double(index) + 2)
            XCTAssertEqual(session.phase, .navigating, "\(name) \(Int(distance))")
            if let limit = road.limit { limits.append(limit) }
            let lanes = session.laneHint?.lanes.map { $0.isRecommended ? "●" : "○" }.joined()
            let signal = session.signalNumber.map { " 第 \($0) 個紅綠燈" } ?? ""
            let state = "速限 \(road.limit.map(String.init) ?? "無")\(road.isLimitEstimated ? " 推定" : "")\(road.isStacked ? " 分不清上下層" : "")\(lanes.map { " 車道 \($0)" } ?? "")\(signal)"
            if state != shown {
                shown = state
                log(name, "\(Int(distance)) \(state)")
                if road.limit == nil, let point = geometry.coordinate(at: distance + 30) {
                    log(name, "　附近道路 \(source.describe(near: point))")
                }
            }
            for text in voice.spoken.dropFirst(spoken) { log(name, "\(Int(distance)) 語音：\(text)") }
            spoken = voice.spoken.count
            if !hasSaved, distance >= crossing.distance - 250 {
                hasSaved = true
                let view = try XCTUnwrap(window.firstDescendant(of: MKMapView.self))
                // 等地圖圖磚載入；程式啟動後第一次顯示地圖時特別慢。
                for _ in 0..<2 {
                    try await Task.sleep(for: .seconds(6))
                    let vehicle = try XCTUnwrap(session.vehicle?.coordinate)
                    log(name, "視角 \(view.followState(of: vehicle))")
                    // 視角跑掉時，畫面上會沒有車輛與路線。
                    XCTAssertLessThan(view.camera.centerCoordinate.distance(to: vehicle), 60, name)
                }
                try window.save(as: "interchange-\(["穿越": "under", "上國道": "enter", "下國道": "leave"][name] ?? "")")
            }
        }
        return (limits, road.cameras.map(\.camera.address))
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

/// 保留查到的道路，速限空白時可印出原因。
@MainActor
private final class RecordingRoads: RoadDataProviding {
    private var ways: [RoadWay] = []

    func network(along path: [CLLocationCoordinate2D]) async throws -> RoadNetwork {
        let result = try await OverpassClient().network(along: path)
        ways += result.ways
        return result
    }

    func describe(near point: CLLocationCoordinate2D) -> [String] {
        ways.compactMap { way in
            let offset = zip(way.coordinates, way.coordinates.dropFirst())
                .map { point.distance(toSegmentFrom: $0, to: $1) }.min() ?? .infinity
            guard offset < 25 else { return nil }
            return "\(Int(offset))m \(way.highway) 速限\(way.forwardLimit.map(String.init) ?? "無") 層\(way.layer)\(way.isOneway ? " 單行" : "")"
        }
    }
}
