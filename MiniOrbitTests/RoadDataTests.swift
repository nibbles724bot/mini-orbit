import CoreLocation
import MapKit
import XCTest
@testable import MiniOrbit

@MainActor
private final class FakeRoads: RoadDataProviding {
    var results: [RoadNetwork?]
    private(set) var requests = 0

    init(_ results: [RoadNetwork?]) { self.results = results }

    func network(along path: [CLLocationCoordinate2D]) async throws -> RoadNetwork {
        requests += 1
        guard let next = results.isEmpty ? nil : results.removeFirst() else { throw OverpassClient.Failure.badResponse }
        return next
    }
}

@MainActor
final class RoadDataTests: XCTestCase {
    private let route = Fixture.route()

    private func way(
        _ points: [(Double, Double)],
        limit: Int?,
        backward: Int? = nil,
        oneway: Bool = false,
        layer: Int = 0,
        nodes: [Int] = []
    ) -> RoadWay {
        RoadWay(
            nodes: nodes,
            coordinates: points.map { Fixture.point(north: $0.0, east: $0.1) },
            forwardLimit: limit,
            backwardLimit: backward ?? limit,
            isOneway: oneway,
            layer: layer
        )
    }

    private func features(_ ways: [RoadWay], signals: [Int: CLLocationCoordinate2D] = [:]) -> RoadFeatures {
        RoadMatcher.features(of: RoadNetwork(ways: ways, signals: signals), on: route.geometry, in: 0...3000)
    }

    private func limit(_ features: RoadFeatures, at position: Double) -> Int? {
        features.zones.last { $0.range.contains(position) }?.limit
    }

    func testLimitsFollowTheRoad() {
        let result = features([
            way([(0, 3), (1000, 3)], limit: 50),
            way([(1000, 3), (2000, 3)], limit: 70),
            // 橫向道路不應影響。
            way([(500, -300), (500, 300)], limit: 30),
        ])
        XCTAssertEqual(limit(result, at: 500), 50)
        XCTAssertEqual(limit(result, at: 1500), 70)
        XCTAssertNil(limit(result, at: 2600))
    }

    func testDirectionSelectsLimit() {
        // 道路由北往南繪製，路線往北，因此採用反向速限；單行道逆向則不採用。
        XCTAssertEqual(limit(features([way([(2000, 0), (0, 0)], limit: 40, backward: 60)]), at: 800), 60)
        XCTAssertNil(limit(features([way([(2000, 0), (0, 0)], limit: 40, oneway: true)]), at: 800))
    }

    func testStackedRoadsShowNothing() {
        let signal = [7: Fixture.point(north: 800, east: 2)]
        let result = features([
            way([(0, 0), (2000, 0)], limit: 70, layer: 1, nodes: [10, 11]),
            way([(0, 3), (800, 2), (2000, 3)], limit: 50, nodes: [1, 7, 2]),
        ], signals: signal)
        XCTAssertNil(limit(result, at: 800))
        XCTAssertTrue(result.signals.isEmpty)
        XCTAssertTrue(result.stacked.contains { $0.contains(800) })
    }

    /// 平面道路全長存在；匝道在 400 公尺處接上高架，之後兩層重疊。
    private var stackedNetwork: RoadNetwork {
        RoadNetwork(ways: [
            way([(0, 0), (800, 0), (2000, 0)], limit: 50, nodes: [1, 2, 3]),
            way([(400, 2), (2000, 2)], limit: 70, layer: 1, nodes: [10, 11]),
        ], signals: [2: Fixture.point(north: 800, east: 0)])
    }

    func testContinuityKeepsTheSameLevel() {
        // 一路開在平面道路上，沒有經過匝道，因此維持平面。
        let ground = RoadMatcher.features(of: stackedNetwork, on: route.geometry, in: 0...2000)
        XCTAssertEqual(limit(ground, at: 1000), 50)
        XCTAssertEqual(ground.signals.count, 1)
        XCTAssertTrue(ground.stacked.isEmpty)

        // 從匝道進入，因此是高架，下方的紅綠燈不算。
        let elevated = RoadMatcher.features(
            of: stackedNetwork, on: route.geometry, in: 500...2000, enteringFrom: [10]
        )
        XCTAssertEqual(limit(elevated, at: 1000), 70)
        XCTAssertTrue(elevated.signals.isEmpty)
    }

    func testDriverChoosesLevelUntilRoadsSeparate() async throws {
        // 兩層從起點就重疊，無從判斷。
        let network = RoadNetwork(ways: [
            way([(0, 0), (1500, 0)], limit: 50),
            way([(0, 2), (1500, 2)], limit: 70, layer: 1),
        ])
        let guide = RoadGuide(provider: FakeRoads([network]))
        guide.follow(route)
        for _ in 0..<300 where !guide.isStacked { try await Task.sleep(for: .milliseconds(10)) }
        guide.update(progress: 700)
        XCTAssertNil(guide.limit)
        guide.choose(.elevated)
        XCTAssertEqual(guide.limit, 70)
        guide.choose(.ground)
        XCTAssertEqual(guide.limit, 50)
        guide.update(progress: 1800)
        XCTAssertEqual(guide.level, .automatic)
        XCTAssertFalse(guide.isStacked)
    }

    func testForksShowWhichSideToTake() {
        func forks(_ main: String, straight: String, left: String) -> [RoadFork] {
            var ways = [
                way([(0, 0), (500, 0), (1000, 0)], limit: 60, oneway: true, nodes: [1, 2, 3]),
                way([(1000, 0), (1100, -15), (1500, -150)], limit: 60, oneway: true, nodes: [3, 4, 5]),
                way([(1000, 0), (1500, 0), (2000, 0)], limit: 60, oneway: true, nodes: [3, 6, 7]),
            ]
            ways[0].highway = main
            ways[1].highway = left
            ways[2].highway = straight
            ways[2].destination = "桃園"
            return features(ways).forks
        }
        // 匝道分成兩條，路線走右邊。
        let split = forks("motorway_link", straight: "motorway_link", left: "motorway_link")
        XCTAssertEqual(split.map(\.side), [.right])
        XCTAssertEqual(split.first?.position ?? 0, 1000, accuracy: 2)
        XCTAssertEqual(split.first?.destination, "桃園")
        // 國道分流。
        XCTAssertEqual(forks("motorway", straight: "motorway", left: "motorway").count, 1)
        // 沿主線經過出口、一般道路的岔路都不提示。
        XCTAssertTrue(forks("motorway", straight: "motorway", left: "motorway_link").isEmpty)
        XCTAssertTrue(forks("primary", straight: "primary", left: "primary").isEmpty)
    }

    func testLanesAndSignalsBeforeTheTurn() async throws {
        var road = way([(0, 0), (900, 0), (2000, 0)], limit: 50, nodes: [1, 2, 3])
        road.forwardLanes = RoadLane.parse("left|through|right")
        road.backwardLanes = RoadLane.parse("through|through")
        let guide = RoadGuide(provider: FakeRoads([RoadNetwork(ways: [road], signals: [
            2: Fixture.point(north: 900, east: 0), 3: Fixture.point(north: 2000, east: 0),
        ])]))
        guide.follow(route)
        for _ in 0..<300 where guide.limit == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(guide.laneHint(at: 2000, for: .right)?.lanes.map(\.isRecommended), [false, false, true])
        XCTAssertEqual(guide.signalNumber(at: 2000), 2)
        guide.update(progress: 1000)
        XCTAssertEqual(guide.signalNumber(at: 2000), 1)
        // 轉彎處沒有紅綠燈。
        XCTAssertNil(guide.signalNumber(at: 1500))
    }

    func testSignalsAreGroupedPerJunction() {
        let result = features(
            [way([(0, 0), (500, 0), (520, 0), (1200, 0), (2000, 0)], limit: 50, nodes: [1, 2, 3, 4, 5])],
            signals: [
                2: Fixture.point(north: 500, east: 0),
                3: Fixture.point(north: 520, east: 0),
                4: Fixture.point(north: 1200, east: 0),
                // 不在行駛道路上的紅綠燈。
                99: Fixture.point(north: 900, east: 10),
            ]
        )
        XCTAssertEqual(result.signals.map { ($0.position / 10).rounded() * 10 }, [500, 1200])
    }

    func testDecoding() throws {
        let json = """
        {"elements":[
        {"type":"way","id":1,"nodes":[5,6],"geometry":[{"lat":25,"lon":121},{"lat":25.1,"lon":121}],
         "tags":{"highway":"primary","maxspeed":"50","maxspeed:backward":"30 mph","layer":"1"}},
        {"type":"node","id":6,"lat":25.1,"lon":121,"tags":{"highway":"traffic_signals"}}]}
        """
        let network = try OverpassClient.decode(Data(json.utf8))
        XCTAssertEqual(network.ways.first?.forwardLimit, 50)
        XCTAssertEqual(network.ways.first?.backwardLimit, 48)
        XCTAssertEqual(network.ways.first?.layer, 1)
        XCTAssertNotNil(network.signals[6])
        XCTAssertNil(OverpassClient.speed("TW:urban"))
    }

    func testTaipeiLimits() {
        func limit(_ name: String?, _ highway: String = "primary", _ extra: [String: String] = [:]) -> TaipeiSpeedLimits.Limit? {
            var tags = extra
            tags["name"] = name
            tags["highway"] = highway
            return TaipeiSpeedLimits.limit(for: tags)
        }
        XCTAssertEqual(limit("忠孝東路五段"), .init(value: 50, isEstimated: true))
        XCTAssertEqual(limit("市民大道三段"), .init(value: 40, isEstimated: false))
        XCTAssertEqual(limit("市民大道七段"), .init(value: 50, isEstimated: true))
        XCTAssertEqual(limit("市民大道高架道路", "trunk", ["layer": "1"]), .init(value: 80, isEstimated: false))
        XCTAssertEqual(limit("承德路七段"), .init(value: 60, isEstimated: false))
        XCTAssertEqual(limit("永吉路", "tertiary", ["lanes": "2"])?.value, 50)
        // 無法確定的一律不推定。
        XCTAssertNil(limit("永吉路", "tertiary"))
        XCTAssertNil(limit("永吉路30巷", "secondary"))
        XCTAssertNil(limit("忠孝東路五段", "primary_link"))
        XCTAssertNil(limit("市民大道三段", "primary", ["layer": "1"]))
        XCTAssertNil(limit("環河快速道路", "trunk"))
        XCTAssertNil(limit("大度路三段"))
        XCTAssertNil(limit("市民大道"))
        XCTAssertNil(limit(nil))
    }

    func testTaipeiLimitsApplyOnlyInsideTaipeiAndNeverOverrideTags() throws {
        func way(_ id: Int, _ tags: String) -> String {
            #"{"type":"way","id":\#(id),"nodes":[1,2],"geometry":[{"lat":25,"lon":121},{"lat":25.1,"lon":121}],"tags":{\#(tags)}}"#
        }
        let json = #"{"elements":[{"type":"way","id":1},{"type":"way","id":3},{"type":"way","id":4},"#
            + [
                way(1, #""highway":"primary","name":"信義路五段""#),
                way(2, #""highway":"primary","name":"中山路一段""#),
                way(3, #""highway":"primary","name":"信義路五段","maxspeed":"40""#),
                way(4, #""highway":"primary","name":"信義路五段","maxspeed":"signals""#),
            ].joined(separator: ",") + "]}"
        let ways = try OverpassClient.decode(Data(json.utf8)).ways
        XCTAssertEqual(ways.map(\.forwardLimit), [50, nil, 40, nil])
        XCTAssertEqual(ways.map(\.isEstimated), [true, false, false, false])
    }

    func testEstimatedZoneStaysSeparate() async throws {
        var estimated = way([(1000, 0), (2000, 0)], limit: 50)
        estimated.isEstimated = true
        let guide = RoadGuide(provider: FakeRoads([RoadNetwork(ways: [way([(0, 0), (1000, 0)], limit: 50), estimated])]))
        guide.follow(route)
        for _ in 0..<300 where guide.limit == nil { try await Task.sleep(for: .milliseconds(10)) }
        guide.update(progress: 500)
        XCTAssertFalse(guide.isLimitEstimated)
        guide.update(progress: 1500)
        XCTAssertEqual(guide.limit, 50)
        XCTAssertTrue(guide.isLimitEstimated)
    }

    func testGuideReportsLimitAndSignals() async throws {
        let network = RoadNetwork(
            ways: [way([(0, 0), (1200, 0), (2000, 0)], limit: 50, nodes: [1, 2, 3])],
            signals: [2: Fixture.point(north: 1200, east: 0)]
        )
        let provider = FakeRoads([network])
        let guide = RoadGuide(provider: provider)
        guide.follow(route)
        for _ in 0..<300 where guide.signals.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        guide.update(progress: 1000)
        XCTAssertEqual(guide.limit, 50)
        XCTAssertEqual(guide.signals.first?.position ?? 0, 1200, accuracy: 3)
        XCTAssertEqual(provider.requests, 1)
        guide.stop()
        XCTAssertNil(guide.limit)
    }

    func testSpeedingAlertNeedsSustainedExcess() async throws {
        let guide = RoadGuide(provider: FakeRoads([RoadNetwork(ways: [way([(0, 0), (2000, 0)], limit: 50)])]))
        guide.follow(route)
        for _ in 0..<300 where guide.limit == nil { try await Task.sleep(for: .milliseconds(10)) }
        func alert(_ kmh: Double, _ time: TimeInterval) -> String? {
            guide.takeSpeedAlert(speed: kmh / 3.6, at: Date(timeIntervalSinceReferenceDate: time))
        }
        XCTAssertNil(alert(65, 0))
        XCTAssertNil(alert(55, 3))
        XCTAssertNil(alert(65, 4))
        XCTAssertEqual(alert(65, 9), "已超速，速限50")
        XCTAssertNil(alert(65, 20))
        // 降到速限以下後重新計算。
        XCTAssertNil(alert(48, 21))
        XCTAssertNil(alert(65, 22))
        XCTAssertNotNil(alert(65, 27))
        guide.warnsOfSpeeding = { false }
        XCTAssertNil(alert(48, 28))
        XCTAssertNil(alert(65, 29))
        XCTAssertNil(alert(65, 40))
    }

    func testDisabledGuideSendsNothing() async throws {
        let provider = FakeRoads([RoadNetwork()])
        let guide = RoadGuide(provider: provider)
        guide.isEnabled = { false }
        guide.follow(route)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(provider.requests, 0)
    }

    /// 用真實路線與真實道路資料確認涵蓋率。服務無法使用時略過。
    func testLiveTaipeiRoute() async throws {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 25.0478, longitude: 121.5170)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 25.0330, longitude: 121.5645)))
        let plan: RoutePlan
        let network: RoadNetwork
        do {
            let response = try await MKDirections(request: request).calculate()
            plan = RoutePlan(route: try XCTUnwrap(response.routes.first))
            network = try await OverpassClient().network(along: plan.geometry.path(in: 0...plan.geometry.length))
        } catch {
            throw XCTSkip("線上服務無法使用：\(error)")
        }
        let started = Date.now
        let result = RoadMatcher.features(of: network, on: plan.geometry, in: 0...plan.geometry.length)
        let covered = result.zones.reduce(0) { $0 + $1.range.upperBound - $1.range.lowerBound }
        print("ROAD ways=\(network.ways.count) limited=\(network.ways.filter { $0.forwardLimit != nil }.count) estimated=\(network.ways.filter(\.isEstimated).count) nodes=\(network.signals.count)")
        print("ROAD length=\(plan.geometry.length) covered=\(covered) signals=\(result.signals.count) time=\(Date.now.timeIntervalSince(started))")
        print("ROAD stacked=\(result.stacked.map { "\(Int($0.lowerBound))-\(Int($0.upperBound))" })")
        for zone in result.zones { print("ROAD zone \(Int(zone.range.lowerBound))-\(Int(zone.range.upperBound)) \(zone.limit)\(zone.isEstimated ? " 推定" : "")") }
        XCTAssertFalse(network.ways.isEmpty)
        XCTAssertTrue(result.zones.allSatisfy { (10...120).contains($0.limit) })
    }
}
