import CoreLocation

struct RoadWay {
    let nodes: [Int]
    let coordinates: [CLLocationCoordinate2D]
    /// km/h；與道路繪製方向相同、相反兩個方向的速限。
    let forwardLimit: Int?
    let backwardLimit: Int?
    let isOneway: Bool
    /// 高架、地下道與平面道路的層級不同。
    let layer: Int
    /// 速限為推定值，不是圖資或官方表列。
    var isEstimated = false
    /// 圖資的道路分級，例如 motorway_link。
    var highway = ""
    /// 路標上的往向。
    var destination: String?
    /// 路口前各車道的方向。
    var forwardLanes: [RoadLane] = []
    var backwardLanes: [RoadLane] = []
}

struct RoadNetwork {
    var ways: [RoadWay] = []
    /// 紅綠燈的節點 ID 與位置。
    var signals: [Int: CLLocationCoordinate2D] = [:]
}

struct SpeedZone: Equatable {
    let range: ClosedRange<Double>
    let limit: Int
    var isEstimated = false
}

struct RoadSignal: Equatable {
    /// 路線里程。
    let position: Double
    let coordinate: CLLocationCoordinate2D

    static func == (lhs: RoadSignal, rhs: RoadSignal) -> Bool {
        lhs.position == rhs.position
            && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
    }
}

/// 高架與平面道路重疊時採用哪一層。
enum RoadLevel: CaseIterable {
    case automatic, elevated, ground
}

struct RoadFeatures: Equatable {
    var zones: [SpeedZone] = []
    var signals: [RoadSignal] = []
    /// 上下層重疊、需要駕駛確認的路段。
    var stacked: [ClosedRange<Double>] = []
    /// 上下層重疊、但已判斷出所在層級的路段。
    var elevated: [ClosedRange<Double>] = []
    var ground: [ClosedRange<Double>] = []
    /// 最後所在道路的節點，讓下一段接續判斷。
    var exitNodes: Set<Int> = []
    var forks: [RoadFork] = []
    var laneZones: [LaneZone] = []
}

/// 把道路資料對應到路線上。無法確定在哪條路時不給結果，因為錯的速限比沒有速限更糟。
enum RoadMatcher {
    private static let sampleSpacing = 20.0
    private static let maxOffset = 18.0
    private static let maxAngle = 30.0
    /// 分數差距小於此值就視為分不出來。
    private static let ambiguity = 6.0
    /// 兩條路銜接處的短暫空白沿用前一段速限。
    private static let maxGap = 60.0
    /// 同一路口常有多個紅綠燈節點。
    private static let signalSpacing = 40.0

    private struct Segment {
        let way: Int
        let start: CLLocationCoordinate2D
        let end: CLLocationCoordinate2D
        let bearing: Double
    }

    static func features(
        of network: RoadNetwork,
        on route: RouteGeometry,
        in range: ClosedRange<Double>,
        level: RoadLevel = .automatic,
        enteringFrom entryNodes: Set<Int> = []
    ) -> RoadFeatures {
        let segments = network.ways.enumerated().flatMap { index, way in
            zip(way.coordinates, way.coordinates.dropFirst()).map {
                Segment(way: index, start: $0, end: $1, bearing: $0.bearing(to: $1))
            }
        }

        var samples: [(position: Double, limit: Int?, isEstimated: Bool)] = []
        var signalNodes = Set<Int>()
        var stacked: [ClosedRange<Double>] = []
        var elevated: [ClosedRange<Double>] = []
        var ground: [ClosedRange<Double>] = []
        var currentNodes = entryNodes
        var track: [(position: Double, ways: Set<Int>)] = []
        var laneZones: [LaneZone] = []
        for position in stride(from: range.lowerBound, through: range.upperBound, by: sampleSpacing) {
            guard let point = route.coordinate(at: position),
                  let before = route.coordinate(at: position - 10),
                  let after = route.coordinate(at: position + 10) else { continue }
            var candidates = candidates(near: point, heading: before.bearing(to: after), segments, network.ways)
            if layers(of: candidates, network.ways).count > 1 {
                candidates = resolve(candidates, network.ways, level: level, from: currentNodes)
                let remaining = layers(of: candidates, network.ways)
                if remaining.count > 1 {
                    extend(&stacked, to: position)
                } else if let layer = remaining.first {
                    if layer > 0 { extend(&elevated, to: position) } else { extend(&ground, to: position) }
                }
            }
            if !candidates.isEmpty {
                currentNodes = Set(candidates.flatMap { network.ways[$0.way].nodes })
            }
            let limits = Set(candidates.map(\.limit))
            samples.append((
                position,
                limits.count == 1 ? limits.first ?? nil : nil,
                candidates.contains { network.ways[$0.way].isEstimated }
            ))
            // 分不清在哪條路上時不提示車道。
            if candidates.count == 1, let index = candidates.first?.way {
                let lanes = lanes(of: network.ways[index], at: point, heading: before.bearing(to: after))
                if let last = laneZones.last, last.lanes == lanes, position - last.range.upperBound <= sampleSpacing {
                    laneZones[laneZones.count - 1] = LaneZone(range: last.range.lowerBound...position, lanes: lanes)
                } else if !lanes.isEmpty {
                    laneZones.append(LaneZone(range: position...position, lanes: lanes))
                }
            }
            // 高架下方的紅綠燈與高架上的車無關。
            if layers(of: candidates, network.ways).count == 1 {
                track.append((position, Set(candidates.map(\.way))))
                for candidate in candidates {
                    signalNodes.formUnion(network.ways[candidate.way].nodes.filter { network.signals[$0] != nil })
                }
            }
        }
        return RoadFeatures(
            zones: zones(from: samples),
            signals: signals(signalNodes.compactMap { network.signals[$0] }, on: route, in: range),
            stacked: stacked,
            elevated: elevated,
            ground: ground,
            exitNodes: currentNodes,
            forks: ForkFinder(ways: network.ways, route: route).forks(along: track, before: range.upperBound),
            laneZones: laneZones
        )
    }

    private static func lanes(of way: RoadWay, at point: CLLocationCoordinate2D, heading: Double) -> [RoadLane] {
        guard !way.forwardLanes.isEmpty || !way.backwardLanes.isEmpty else { return [] }
        let segments = zip(way.coordinates, way.coordinates.dropFirst())
        guard let nearest = segments.min(by: {
            point.distance(toSegmentFrom: $0.0, to: $0.1) < point.distance(toSegmentFrom: $1.0, to: $1.1)
        }) else { return [] }
        let turn = (nearest.0.bearing(to: nearest.1) - heading + 540).truncatingRemainder(dividingBy: 360) - 180
        return abs(turn) < 90 ? way.forwardLanes : way.backwardLanes
    }

    private static func extend(_ ranges: inout [ClosedRange<Double>], to position: Double) {
        if let last = ranges.last, position - last.upperBound <= maxGap {
            ranges[ranges.count - 1] = last.lowerBound...position
        } else {
            ranges.append(position...position)
        }
    }

    private static func layers(of candidates: [(way: Int, limit: Int?)], _ ways: [RoadWay]) -> Set<Int> {
        Set(candidates.map { ways[$0.way].layer })
    }

    /// 上下層重疊時先看駕駛的選擇；否則只留下與前一段路相連的道路，
    /// 因為車子不經過匝道就不會換層。
    private static func resolve(
        _ candidates: [(way: Int, limit: Int?)],
        _ ways: [RoadWay],
        level: RoadLevel,
        from nodes: Set<Int>
    ) -> [(way: Int, limit: Int?)] {
        let layers = layers(of: candidates, ways)
        switch level {
        case .elevated:
            return candidates.filter { ways[$0.way].layer == layers.max() }
        case .ground:
            return candidates.filter { ways[$0.way].layer == layers.min() }
        case .automatic:
            let connected = candidates.filter { !nodes.isDisjoint(with: ways[$0.way].nodes) }
            return connected.isEmpty ? candidates : connected
        }
    }

    /// 與行進方向一致的道路中，分數最好以及與它難分高下的全部道路。
    private static func candidates(
        near point: CLLocationCoordinate2D,
        heading: Double,
        _ segments: [Segment],
        _ ways: [RoadWay]
    ) -> [(way: Int, limit: Int?)] {
        // 先用經緯度粗篩，0.0005 度約 50 公尺。
        let reach = 0.0005
        var best: [Int: (score: Double, limit: Int?)] = [:]
        for segment in segments {
            guard min(segment.start.latitude, segment.end.latitude) - reach < point.latitude,
                  max(segment.start.latitude, segment.end.latitude) + reach > point.latitude,
                  min(segment.start.longitude, segment.end.longitude) - reach < point.longitude,
                  max(segment.start.longitude, segment.end.longitude) + reach > point.longitude else { continue }

            let way = ways[segment.way]
            let difference = abs((segment.bearing - heading + 540).truncatingRemainder(dividingBy: 360) - 180)
            let isBackward = difference > 90
            if isBackward, way.isOneway { continue }
            let angle = isBackward ? 180 - difference : difference
            guard angle <= maxAngle else { continue }
            let offset = point.distance(toSegmentFrom: segment.start, to: segment.end)
            guard offset <= maxOffset else { continue }

            let score = offset + angle * 0.3
            if score < best[segment.way]?.score ?? .infinity {
                best[segment.way] = (score, isBackward ? way.backwardLimit : way.forwardLimit)
            }
        }
        guard let lowest = best.values.map(\.score).min() else { return [] }
        return best.filter { $0.value.score <= lowest + ambiguity }.map { ($0.key, $0.value.limit) }
    }

    private static func zones(from samples: [(position: Double, limit: Int?, isEstimated: Bool)]) -> [SpeedZone] {
        var zones: [SpeedZone] = []
        for sample in samples {
            guard let limit = sample.limit else { continue }
            if let last = zones.last, sample.position - last.range.upperBound <= maxGap {
                if last.limit == limit, last.isEstimated == sample.isEstimated {
                    zones[zones.count - 1] = SpeedZone(range: last.range.lowerBound...sample.position, limit: limit, isEstimated: last.isEstimated)
                    continue
                }
                zones[zones.count - 1] = SpeedZone(range: last.range.lowerBound...sample.position, limit: last.limit, isEstimated: last.isEstimated)
            }
            zones.append(SpeedZone(range: sample.position...sample.position, limit: limit, isEstimated: sample.isEstimated))
        }
        return zones.filter { $0.range.upperBound > $0.range.lowerBound }
    }

    private static func signals(
        _ coordinates: [CLLocationCoordinate2D],
        on route: RouteGeometry,
        in range: ClosedRange<Double>
    ) -> [RoadSignal] {
        let positions = coordinates
            .compactMap { route.match($0, in: range, near: range.lowerBound) }
            .filter { $0.offset <= maxOffset }
            .map(\.distance)
            .sorted()
        var result: [RoadSignal] = []
        for position in positions {
            if let last = result.last, position - last.position < signalSpacing { continue }
            if let coordinate = route.coordinate(at: position) {
                result.append(RoadSignal(position: position, coordinate: coordinate))
            }
        }
        return result
    }
}

extension CLLocationCoordinate2D {
    func distance(toSegmentFrom start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let a = offset(to: start), b = offset(to: end)
        let dx = b.x - a.x, dy = b.y - a.y
        let squared = dx * dx + dy * dy
        let t = squared > 0 ? min(max(-(a.x * dx + a.y * dy) / squared, 0), 1) : 0
        let x = a.x + dx * t, y = a.y + dy * t
        return (x * x + y * y).squareRoot()
    }
}
