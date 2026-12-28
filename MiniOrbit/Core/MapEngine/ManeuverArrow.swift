import CoreLocation

/// 畫在路線上的轉彎箭頭，標出下一個動作的位置與方向。
enum ManeuverArrow {
    private static let reach = 35.0
    private static let barb = 13.0
    private static let barbAngle = 140.0

    /// 箭身與箭頭兩條折線；沒有空間可畫時為空。
    static func lines(on route: RouteGeometry, at position: Double) -> [[CLLocationCoordinate2D]] {
        let start = max(position - reach, 0)
        let end = min(position + reach, route.length)
        guard end - position > 5,
              let first = route.coordinate(at: start),
              let tip = route.coordinate(at: end),
              let before = route.coordinate(at: end - 5) else { return [] }
        let bearing = before.bearing(to: tip)
        return [
            [first] + route.coordinates(between: start, and: end) + [tip],
            [
                tip.moved(by: barb, bearing: bearing - barbAngle),
                tip,
                tip.moved(by: barb, bearing: bearing + barbAngle),
            ],
        ]
    }
}
