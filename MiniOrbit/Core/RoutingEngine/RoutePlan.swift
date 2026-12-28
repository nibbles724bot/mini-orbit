import CoreLocation

/// MapKit 不提供轉彎類型，因此由路線幾何推算，只用來選圖示；文字仍以 MapKit 指示為準。
enum Turn: Equatable {
    case straight, slightLeft, left, slightRight, right, uTurn, arrive
    /// 叉路靠左、靠右。角度太小，只看幾何會誤判成直行。
    case keepLeft, keepRight

    init(angle: Double) {
        switch abs(angle) {
        case ..<20: self = .straight
        case ..<50: self = angle < 0 ? .slightLeft : .slightRight
        case ..<150: self = angle < 0 ? .left : .right
        default: self = .uTurn
        }
    }
}

extension Turn {
    /// 分隔島道路的迴轉在幾何上是連續兩個同向轉彎，所以要再往前看一段。
    /// 指示明確寫出迴轉時直接採用。
    init(geometry: RouteGeometry, at position: Double, instruction: String = "") {
        guard position < geometry.length - 1 else {
            self = .arrive
            return
        }
        if instruction.contains("迴轉") || instruction.localizedCaseInsensitiveContains("U-turn") {
            self = .uTurn
            return
        }
        if instruction.contains("靠") || instruction.localizedCaseInsensitiveContains("keep ") {
            switch Self.side(in: instruction) {
            case .left: self = .keepLeft; return
            case .right: self = .keepRight; return
            default: break
            }
        }
        let angle = geometry.turnAngle(at: position)
        let beyond = geometry.turnAngle(at: position, leaving: 40)
        self = abs(angle) >= 50 && abs(beyond) >= 150 ? .uTurn : Turn(angle: angle)
    }

    /// 指示文字提到的方向；沒提到或兩邊都提到時為 nil。
    static func side(in instruction: String) -> RoadFork.Side? {
        func mentions(_ zh: String, _ en: String) -> Bool {
            instruction.range(of: "[靠向偏往朝]\(zh)|\(zh)[轉側前線]", options: .regularExpression) != nil
                || instruction.range(of: "\\b\(en)\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
        switch (mentions("左", "left"), mentions("右", "right")) {
        case (true, false): return .left
        case (false, true): return .right
        default: return nil
        }
    }

    var isFork: Bool { self == .keepLeft || self == .keepRight }

    /// 角度小到可能其實是叉路，可以用圖資補上方向。
    var mayBeFork: Bool {
        switch self {
        case .straight, .slightLeft, .slightRight, .keepLeft, .keepRight: true
        case .left, .right, .uTurn, .arrive: false
        }
    }
}

struct RouteStep: Equatable {
    let instruction: String
    /// 執行此指示的位置，以路線里程表示。
    let position: Double
    let turn: Turn
}

struct RoutePlan: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let travelTime: TimeInterval
    let hasTolls: Bool
    let geometry: RouteGeometry
    let steps: [RouteStep]

    /// 路名與收費資訊。
    var summary: String {
        [name, hasTolls ? "含收費路段" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func == (lhs: RoutePlan, rhs: RoutePlan) -> Bool { lhs.id == rhs.id }
}
