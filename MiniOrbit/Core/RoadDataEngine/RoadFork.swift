import CoreLocation

/// 匝道、交流道與快速道路上的叉路，以及路線要走的那一邊。
struct RoadFork: Equatable {
    enum Side { case left, middle, right }

    /// 分岔點的路線里程。
    let position: Double
    let side: Side
    /// 圖資標示的往向，例如「桃園」。
    var destination: String?
}

/// 從道路的連接關係找出叉路。MapKit 不一定會提示匝道內的分岔，也常只說「直行」。
struct ForkFinder {
    private static let maxOffset = 18.0
    private static let maxAngle = 60.0
    /// 從分岔點往前走這麼遠，再比較各條路與路線的距離。
    private static let probe = 120.0
    private static let minProbe = 40.0
    /// 其他岔路至少要比選中的多偏離這麼多，否則視為分不出來。
    private static let minSeparation = 6.0
    private static let duplicateSpacing = 30.0
    private static let searchAhead = 40.0

    private struct Edge {
        let way: Int
        let index: Int
        let step: Int
    }

    private let ways: [RoadWay]
    private let route: RouteGeometry
    /// 從各節點出發可以走的路。
    private var outgoing: [Int: [Edge]] = [:]

    init(ways: [RoadWay], route: RouteGeometry) {
        self.ways = ways
        self.route = route
        for (index, way) in ways.enumerated() where way.nodes.count == way.coordinates.count {
            for position in way.nodes.indices {
                if position + 1 < way.nodes.count {
                    outgoing[way.nodes[position], default: []].append(Edge(way: index, index: position, step: 1))
                }
                if position > 0, !way.isOneway {
                    outgoing[way.nodes[position], default: []].append(Edge(way: index, index: position, step: -1))
                }
            }
        }
    }

    /// `track` 是沿路線取樣時所在的道路。
    func forks(along track: [(position: Double, ways: Set<Int>)], before end: Double) -> [RoadFork] {
        var seen = Set<Int>()
        var result: [RoadFork] = []
        for sample in track {
            for index in sample.ways.sorted() where ways[index].nodes.count == ways[index].coordinates.count {
                let way = ways[index]
                for (node, coordinate) in zip(way.nodes, way.coordinates) {
                    guard !seen.contains(node), (outgoing[node]?.count ?? 0) > 1,
                          let match = route.match(
                              coordinate,
                              in: sample.position...(sample.position + Self.searchAhead),
                              near: sample.position
                          ),
                          match.offset <= Self.maxOffset, match.distance < end,
                          arrives(way, at: node, position: match.distance) else { continue }
                    seen.insert(node)
                    if let fork = fork(at: node, position: match.distance, from: way) { result.append(fork) }
                }
            }
        }
        result.sort { $0.position < $1.position }
        return result.reduce(into: []) { kept, fork in
            if let last = kept.last, last.side == fork.side,
               fork.position - last.position < Self.duplicateSpacing { return }
            kept.append(fork)
        }
    }

    /// 這條路是否順著行進方向開到此節點。
    private func arrives(_ way: RoadWay, at node: Int, position: Double) -> Bool {
        guard let heading = heading(before: position), let index = way.nodes.firstIndex(of: node) else { return false }
        let here = way.coordinates[index]
        if index > 0, Self.angle(way.coordinates[index - 1].bearing(to: here), heading) < Self.maxAngle { return true }
        return !way.isOneway && index + 1 < way.coordinates.count
            && Self.angle(way.coordinates[index + 1].bearing(to: here), heading) < Self.maxAngle
    }

    private func heading(before position: Double) -> Double? {
        guard let start = route.coordinate(at: position - 25), let end = route.coordinate(at: position),
              start.distance(to: end) > 1 else { return nil }
        return start.bearing(to: end)
    }

    private func fork(at node: Int, position: Double, from incoming: RoadWay) -> RoadFork? {
        guard let heading = heading(before: position) else { return nil }
        let branches = (outgoing[node] ?? []).compactMap { edge -> (way: RoadWay, path: RouteGeometry)? in
            let way = ways[edge.way]
            guard way.isOneway else { return nil }
            let bearing = way.coordinates[edge.index].bearing(to: way.coordinates[edge.index + edge.step])
            guard Self.angle(bearing, heading) < Self.maxAngle else { return nil }
            return (way, RouteGeometry(coordinates: path(from: edge)))
        }
        guard branches.count > 1, let start = route.coordinate(at: position),
              let reach = branches.map(\.path.length).min().map({ min($0, Self.probe) }), reach >= Self.minProbe
        else { return nil }

        let ends = branches.compactMap { branch -> (way: RoadWay, bearing: Double, offset: Double)? in
            guard let point = branch.path.coordinate(at: reach),
                  let match = route.match(
                      point, in: position...(position + reach + 50), near: position + reach
                  ) else { return nil }
            return (branch.way, start.bearing(to: point), match.offset)
        }
        .sorted { $0.offset < $1.offset }
        guard ends.count == branches.count, let chosen = ends.first, chosen.offset <= Self.maxOffset,
              ends[1].offset - chosen.offset >= Self.minSeparation else { return nil }

        // 沿著主線直行時經過出口不算叉路，否則每個出口都會提示。
        let others = ends.dropFirst().filter { incoming.isLink || chosen.way.isLink || !$0.way.isLink }
        guard !others.isEmpty, incoming.isExpressway || chosen.way.isExpressway else { return nil }
        let turns = others.map { ($0.bearing - chosen.bearing + 540).truncatingRemainder(dividingBy: 360) - 180 }
        let side: RoadFork.Side = turns.allSatisfy { $0 > 0 } ? .left : turns.allSatisfy { $0 < 0 } ? .right : .middle
        return RoadFork(position: position, side: side, destination: chosen.way.destination)
    }

    /// 從分岔點沿著一條岔路往前走，接到下一條路時選最直的。
    private func path(from edge: Edge) -> [CLLocationCoordinate2D] {
        var edge = edge
        var index = edge.index
        var points = [ways[edge.way].coordinates[index]]
        var length = 0.0
        while length < Self.probe, points.count < 200 {
            let way = ways[edge.way]
            let here = way.coordinates[index]
            if way.coordinates.indices.contains(index + edge.step) {
                index += edge.step
                length += here.distance(to: way.coordinates[index])
                points.append(way.coordinates[index])
                continue
            }
            guard points.count > 1 else { break }
            let bearing = points[points.count - 2].bearing(to: here)
            func turn(_ next: Edge) -> Double {
                let coordinates = ways[next.way].coordinates
                return Self.angle(coordinates[next.index].bearing(to: coordinates[next.index + next.step]), bearing)
            }
            guard let next = (outgoing[way.nodes[index]] ?? []).min(by: { turn($0) < turn($1) }),
                  turn(next) < Self.maxAngle else { break }
            edge = next
            index = next.index
        }
        return points
    }

    private static func angle(_ first: Double, _ second: Double) -> Double {
        abs((first - second + 540).truncatingRemainder(dividingBy: 360) - 180)
    }
}

extension RoadWay {
    /// 匝道與連絡道。
    var isLink: Bool { highway.hasSuffix("_link") }
    var isExpressway: Bool { highway.hasPrefix("motorway") || highway.hasPrefix("trunk") }
}

extension [RouteStep] {
    /// 把叉路併入路線指示：MapKit 已有提示的補上方向，沒有提示的另外加入。
    func merging(_ forks: [RoadFork]) -> [RouteStep] {
        var result = self
        var matched = Set<Int>()
        for fork in forks {
            let nearest = indices
                .filter { !matched.contains($0) && self[$0].turn.mayBeFork && abs(self[$0].position - fork.position) <= 120 }
                .min { abs(self[$0].position - fork.position) < abs(self[$1].position - fork.position) }
            if let nearest {
                matched.insert(nearest)
                result[nearest] = self[nearest].keeping(to: fork)
            } else if !contains(where: { abs($0.position - fork.position) <= 60 }) {
                // 緊鄰一般路口的分岔屬於那個轉彎，不另外提示。
                result.append(RouteStep(fork: fork))
            }
        }
        return result.sorted { $0.position < $1.position }
    }
}

private extension RouteStep {
    init(fork: RoadFork) {
        let toward = fork.destination.map { "，往\($0)" } ?? ""
        self.init(instruction: "叉路\(fork.side.text)\(toward)", position: fork.position, turn: fork.side.turn)
    }

    func keeping(to fork: RoadFork) -> RouteStep {
        // 分岔點較早時以它為準，太晚提示會來不及變換車道。
        let position = min(position, fork.position)
        if let side = Turn.side(in: instruction) {
            // 兩邊說法不同時相信 MapKit。
            guard side == fork.side else { return self }
            return RouteStep(instruction: instruction, position: position, turn: fork.side.turn)
        }
        return RouteStep(instruction: "\(fork.side.text)，\(instruction)", position: position, turn: fork.side.turn)
    }
}

private extension RoadFork.Side {
    var text: String {
        switch self {
        case .left: "靠左"
        case .middle: "走中間"
        case .right: "靠右"
        }
    }

    var turn: Turn {
        switch self {
        case .left: .keepLeft
        case .middle: .straight
        case .right: .keepRight
        }
    }
}
