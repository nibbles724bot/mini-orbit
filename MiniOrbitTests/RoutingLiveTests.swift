import CoreLocation
import MapKit
import XCTest
@testable import MiniOrbit

/// 用真實 MapKit 路線確認我們對步驟資料的假設。沒有網路時略過。
@MainActor
final class RoutingLiveTests: XCTestCase {
    func testMapKitStepsFormOneContinuousRoute() async throws {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 25.0478, longitude: 121.5170)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: 25.0330, longitude: 121.5645)))
        let route: MKRoute
        do {
            let response = try await MKDirections(request: request).calculate()
            route = try XCTUnwrap(response.routes.first)
        } catch {
            throw XCTSkip("MapKit 路線服務無法使用：\(error)")
        }

        for step in route.steps {
            print("STEP distance=\(step.distance) points=\(step.polyline.pointCount) \(step.instructions)")
        }
        let plan = RoutePlan(route: route)
        for step in plan.steps {
            print("PLAN position=\(step.position) turn=\(step.turn) \(step.instruction)")
        }
        print("TOTAL route=\(route.distance) plan=\(plan.geometry.length)")

        XCTAssertEqual(plan.geometry.length, route.distance, accuracy: route.distance * 0.03)
        // 指示要落在轉彎的位置，而不是前一個路口。
        XCTAssertEqual(plan.steps.last?.turn, .arrive)
        for step in plan.steps where step.instruction.hasPrefix("右轉") || step.instruction.hasPrefix("左轉") {
            let angle = plan.geometry.turnAngle(at: step.position)
            if step.instruction.hasPrefix("右轉") { XCTAssertGreaterThan(angle, 20, step.instruction) }
            if step.instruction.hasPrefix("左轉") { XCTAssertLessThan(angle, -20, step.instruction) }
        }
    }
}
