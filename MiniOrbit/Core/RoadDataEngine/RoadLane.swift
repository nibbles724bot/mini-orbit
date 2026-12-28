import Foundation

/// 路口前的一個車道，由左到右排列。
struct RoadLane: Equatable {
    /// OpenStreetMap 的方向，例如 through、slight_right。
    let directions: [String]

    /// 解析 `turn:lanes`，例如「left|through|through;right」。
    static func parse(_ text: String?) -> [RoadLane] {
        guard let text, text.contains("|") else { return [] }
        return text.split(separator: "|", omittingEmptySubsequences: false).map { lane in
            let directions = lane.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            // 空白或 none 代表沒有標線，通常是直行。
            return RoadLane(directions: directions.isEmpty || directions == ["none"] ? ["through"] : directions)
        }
    }
}

struct LaneZone: Equatable {
    let range: ClosedRange<Double>
    let lanes: [RoadLane]
}

/// 橫幅上的車道提示。
struct LaneHint: Equatable {
    struct Lane: Equatable {
        /// 要畫出的方向；建議車道會是接下來要走的方向。
        let direction: String
        let isRecommended: Bool
    }

    let lanes: [Lane]

    /// 沒有合適的車道，或每個車道都能走時為 nil。
    init?(_ lanes: [RoadLane], for turn: Turn) {
        for wanted in turn.laneDirections {
            let matches = lanes.map { lane in lane.directions.first { wanted.contains($0) } }
            guard matches.contains(where: { $0 != nil }) else { continue }
            guard matches.contains(where: { $0 == nil }) else { return nil }
            self.lanes = zip(lanes, matches).map { lane, match in
                Lane(direction: match ?? lane.directions[0], isRecommended: match != nil)
            }
            return
        }
        return nil
    }

    /// 給旁白使用的說明。
    var text: String {
        let numbers = lanes.indices.filter { lanes[$0].isRecommended }.map { String($0 + 1) }
        return "共 \(lanes.count) 個車道，走左邊算來第 \(numbers.joined(separator: "、")) 個"
    }
}

private extension Turn {
    /// 適合的車道方向，前面的優先。
    var laneDirections: [Set<String>] {
        switch self {
        case .left: [["left", "sharp_left"], ["slight_left"]]
        case .right: [["right", "sharp_right"], ["slight_right"]]
        case .slightLeft, .keepLeft: [["slight_left", "left"], ["through"]]
        case .slightRight, .keepRight: [["slight_right", "right"], ["through"]]
        case .uTurn: [["reverse"], ["left", "sharp_left"]]
        case .straight, .arrive: []
        }
    }
}
