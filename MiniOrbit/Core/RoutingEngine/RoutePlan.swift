import CoreLocation

/// MapKit 不提供轉彎類型，因此由路線幾何推算，只用來選圖示；文字仍以 MapKit 指示為準。
enum Turn: Equatable {
    case straight, slightLeft, left, slightRight, right, uTurn, arrive

    init(angle: Double) {
        switch abs(angle) {
        case ..<20: self = .straight
        case ..<50: self = angle < 0 ? .slightLeft : .slightRight
        case ..<150: self = angle < 0 ? .left : .right
        default: self = .uTurn
        }
    }
}

struct RouteStep: Equatable {
    let instruction: String
    /// 執行此指示的位置，以路線里程表示。
    let start: Double
    let turn: Turn
}

struct RoutePlan: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let travelTime: TimeInterval
    let hasTolls: Bool
    let geometry: RouteGeometry
    let steps: [RouteStep]

    static func == (lhs: RoutePlan, rhs: RoutePlan) -> Bool { lhs.id == rhs.id }
}
