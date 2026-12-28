import CoreLocation
import MapKit
import XCTest
@testable import MiniOrbit

@MainActor
final class SpeedCameraTests: XCTestCase {
    private let route = Fixture.route()

    private func camera(
        north: Double,
        east: Double = 8,
        limit: Int? = 50,
        heading: Double? = nil,
        isElevated: Bool = false
    ) -> SpeedCamera {
        let point = Fixture.point(north: north, east: east)
        return SpeedCamera(
            latitude: point.latitude, longitude: point.longitude, address: "", limit: limit,
            heading: heading, isTrunkRoad: false, isAverage: false, isElevated: isElevated
        )
    }

    private func wait(for condition: () -> Bool) async throws {
        for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }

    func testParsesOfficialFormat() {
        let csv = """
        \u{FEFF}CityName,RegionName,Address,DeptNm,BranchNm,Longitude,Latitude,direct,limit
        設置縣市,設置市區鄉鎮,設置地址,管轄警局,管轄分局,經度,緯度,拍攝方向,速限
        臺北市,大安區,市民大道三段214號前,臺北市政府警察局,北市警局交通大隊,121.53994,25.044518,西向東,40\r
        臺北市,大安區,市民高架道下光復南路,臺北市政府警察局,,121.552155,25.04448,東西雙向,80
        臺北市,,自強隧道區間測速,臺北市政府警察局,,121.549255,25.090601,南北雙向,50
        某縣,,壞掉的座標,,,0,0,往南,50
        """
        let cameras = SpeedCamera.parse(csv: csv)
        XCTAssertEqual(cameras.map(\.limit), [40, 80, 50])
        XCTAssertEqual(cameras.map(\.heading), [90, nil, nil])
        XCTAssertEqual(cameras.map(\.isElevated), [false, true, false])
        XCTAssertEqual(cameras.map(\.isAverage), [false, false, true])
        XCTAssertTrue(SpeedCamera.parse(csv: "<html>錯誤</html>").isEmpty)
    }

    func testDirectionWordings() {
        let expected: [(String, Double?)] = [
            ("北向南", 180), ("北往南", 180), ("往南", 180), ("南向", 180), ("南下車道", 180), ("往南方向", 180),
            ("北上方向", 0), ("西南向東北", 45), ("東往西向", 270), ("西向東(超速闖紅燈)", 90), ("北向(區間測速)", 0),
            ("雙向", nil), ("南北雙向", nil), ("南北向", nil), ("往大溪方向", nil), ("往台北市", nil), ("往南崁方向", nil), ("往南下方向", 180),
            ("南向60北向70", nil), ("南向北(區間測速) 北向南(區間測速)", nil),
        ]
        for (text, heading) in expected {
            XCTAssertEqual(SpeedCamera.heading(from: text), heading, text)
        }
    }

    func testMatchesOnlyCamerasFacingTheRoute() {
        // 路線往北 2 公里，再往東 1 公里。
        let found = CameraMatcher.cameras([
            camera(north: 1500),
            camera(north: 500, heading: 0),
            camera(north: 800, heading: 180),
            camera(north: 1000, east: 200),
        ], on: route.geometry)
        XCTAssertEqual(found.map { ($0.position / 10).rounded() * 10 }, [500, 1500])
        // 圖示畫在路線上，而不是路邊。
        XCTAssertLessThan(found[0].coordinate.distance(to: Fixture.point(north: 500, east: 0)), 1)
    }

    func testFreewayDirectionFollowsMileage() {
        // 路線後段往東；里程往東遞增，因此是「南下」，即使角度與南方差 90 度。
        func freeway(_ east: Double, _ milestone: Double, _ heading: Double) -> SpeedCamera {
            let point = Fixture.point(north: 2005, east: east)
            return SpeedCamera(
                latitude: point.latitude, longitude: point.longitude, address: "", limit: 100, heading: heading,
                isTrunkRoad: true, isAverage: false, isElevated: false, freeway: "國道一號", milestone: milestone
            )
        }
        let found = CameraMatcher.cameras(
            [
                freeway(200, 30, 180), freeway(300, 30.1, 0), freeway(900, 30.7, 180), freeway(950, 30.8, 0),
                // 里程與座標矛盾的一筆，不能拿來判斷別支的方向。
                freeway(-3000, 30.65, 180),
            ],
            on: route.geometry
        )
        XCTAssertEqual(found.compactMap(\.camera.milestone), [30, 30.7])
    }

    func testCameraCorrectsEstimatedLimit() async throws {
        var road = RoadWay(
            nodes: [1, 2], coordinates: [Fixture.origin, Fixture.point(north: 2000, east: 0)],
            forwardLimit: 50, backwardLimit: 50, isOneway: false, layer: 0
        )
        for (isEstimated, expected) in [(true, 60), (false, 50)] {
            road.isEstimated = isEstimated
            let guide = RoadGuide(
                provider: FixedRoads(result: RoadNetwork(ways: [road])),
                cameras: FakeCameras(items: [camera(north: 1500, limit: 60)])
            )
            guide.follow(route)
            try await wait { guide.limit != nil && !guide.cameras.isEmpty }
            guide.update(progress: 500)
            XCTAssertEqual(guide.limit, expected)
        }
    }

    func testConflictingCameraLimitIsNotSpoken() async throws {
        let road = RoadWay(
            nodes: [1, 2], coordinates: [Fixture.origin, Fixture.point(north: 2000, east: 0)],
            forwardLimit: 100, backwardLimit: 100, isOneway: false, layer: 0
        )
        let guide = RoadGuide(
            provider: FixedRoads(result: RoadNetwork(ways: [road])),
            cameras: FakeCameras(items: [camera(north: 900, limit: 50)])
        )
        guide.follow(route)
        try await wait { guide.limit != nil && !guide.cameras.isEmpty }
        guide.update(progress: 500)
        XCTAssertEqual(guide.takeCameraAlert(), "前方測速照相")
    }

    func testWarnsOnceWithinRange() async throws {
        let guide = RoadGuide(provider: nil, cameras: FakeCameras(items: [camera(north: 1500)]))
        guide.follow(route)
        try await wait { !guide.cameras.isEmpty }
        guide.update(progress: 900)
        XCTAssertNil(guide.takeCameraAlert())
        guide.update(progress: 1050)
        XCTAssertEqual(guide.takeCameraAlert(), "前方測速照相，速限50")
        XCTAssertNil(guide.takeCameraAlert())

        // 重新規劃後不重複播報。
        guide.follow(route)
        try await wait { !guide.cameras.isEmpty }
        guide.update(progress: 1100)
        XCTAssertNotNil(guide.nextCamera)
        XCTAssertNil(guide.takeCameraAlert())
        guide.update(progress: 1600)
        XCTAssertNil(guide.nextCamera)
    }

    func testIgnoresCamerasOnTheOtherLevel() async throws {
        func way(_ limit: Int, _ east: Double, _ layer: Int, _ nodes: [Int]) -> RoadWay {
            RoadWay(
                nodes: nodes,
                coordinates: [Fixture.point(north: 0, east: east), Fixture.point(north: 1500, east: east)],
                forwardLimit: limit, backwardLimit: limit, isOneway: false, layer: layer
            )
        }
        let guide = RoadGuide(
            provider: FixedRoads(result: RoadNetwork(ways: [way(50, 0, 0, [1, 2]), way(80, 2, 1, [3, 4])])),
            cameras: FakeCameras(items: [
                camera(north: 900, limit: 50),
                camera(north: 1100, limit: 80, isElevated: true),
            ])
        )
        guide.follow(route)
        try await wait { guide.isStacked && !guide.cameras.isEmpty }
        // 分不清時兩支都提醒。
        XCTAssertEqual(guide.cameras.count, 2)
        guide.choose(.elevated)
        XCTAssertEqual(guide.cameras.map(\.camera.limit), [80])
        guide.choose(.ground)
        XCTAssertEqual(guide.cameras.map(\.camera.limit), [50])
    }

    /// 確認官方檔案格式沒有改變。網站無法連線時略過。
    func testLiveOfficialData() async throws {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 25.0478, longitude: 121.5170)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 25.0330, longitude: 121.5645)))
        guard let cameras = await SpeedCameraStore().cameras() else { throw XCTSkip("警政署資料無法下載") }
        XCTAssertGreaterThan(cameras.count, 1000)
        print("ROAD cameras=\(cameras.count) directed=\(cameras.filter { $0.heading != nil }.count)")
        guard let route = try? await MKDirections(request: request).calculate().routes.first else {
            throw XCTSkip("路線服務無法使用")
        }
        let plan = try XCTUnwrap(RoutePlan(route: route))
        for item in CameraMatcher.cameras(cameras, on: plan.geometry) {
            print("ROAD camera \(Int(item.position)) \(item.camera.limit ?? 0) \(item.camera.address)")
        }
    }
}
