import CoreLocation
import Observation

/// 行駛時的速限與紅綠燈。分段載入，長途路線不必一次查完；查不到時安靜地不顯示。
@MainActor
@Observable
final class RoadGuide {
    private(set) var limit: Int?
    /// 目前路段上下層重疊且無法自動判斷，介面應提供切換鈕。
    private(set) var isStacked = false
    private(set) var level = RoadLevel.automatic
    /// 到下一個紅綠燈的距離，只在接近時提供。
    private(set) var signalDistance: Double?
    private(set) var signals: [RoadSignal] = []

    @ObservationIgnored var isEnabled: () -> Bool = { true }
    @ObservationIgnored private let provider: RoadDataProviding?
    @ObservationIgnored private var geometry: RouteGeometry?
    /// 每種層級都先算好，切換時立即生效。
    @ObservationIgnored private var features: [RoadLevel: RoadFeatures] = [:]
    @ObservationIgnored private var loadedUntil = 0.0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private var progress = 0.0

    private static let sectionLength = 10_000.0
    private static let lookahead = 4_000.0
    private static let signalRange = 500.0
    private static let retryInterval: TimeInterval = 30

    init(provider: RoadDataProviding?) {
        self.provider = provider
    }

    func follow(_ route: RoutePlan) {
        stop()
        geometry = route.geometry
        update(progress: 0)
    }

    func stop() {
        task?.cancel()
        task = nil
        geometry = nil
        features = [:]
        signals = []
        isStacked = false
        level = .automatic
        limit = nil
        signalDistance = nil
        loadedUntil = 0
        progress = 0
        retryAfter = .distantPast
    }

    func update(progress: Double) {
        self.progress = progress
        isStacked = features[.automatic]?.stacked.contains { $0.contains(progress) } ?? false
        // 離開重疊路段後恢復自動判斷，舊的選擇不一定適用於下一段。
        if !isStacked, level != .automatic { level = .automatic }
        let current = features[level] ?? RoadFeatures()
        if signals != current.signals { signals = current.signals }
        limit = current.zones.last { $0.range.contains(progress) }?.limit
        signalDistance = signals.first { $0.position > progress }
            .map { $0.position - progress }
            .flatMap { $0 <= Self.signalRange ? $0 : nil }
        loadIfNeeded()
    }

    /// 由駕駛確認目前在高架還是平面。
    func choose(_ level: RoadLevel) {
        guard isStacked else { return }
        self.level = level
        update(progress: progress)
    }

    private func loadIfNeeded() {
        guard let provider, let geometry, task == nil, isEnabled(), Date.now >= retryAfter else { return }
        // 從最愛路線中途出發時，跳過已經過去的部分。
        let start = max(loadedUntil, progress - 100, 0)
        guard start < geometry.length, start - progress < Self.lookahead else { return }
        let range = start...min(start + Self.sectionLength, geometry.length)

        task = Task {
            let network = try? await provider.network(along: geometry.path(in: range))
            guard !Task.isCancelled else { return }
            guard let network else {
                task = nil
                retryAfter = .now.addingTimeInterval(Self.retryInterval)
                return
            }
            let entries = features.mapValues(\.exitNodes)
            let found = await Task.detached {
                RoadLevel.allCases.map { level in
                    (level, RoadMatcher.features(
                        of: network,
                        on: geometry,
                        in: range,
                        level: level,
                        enteringFrom: entries[level] ?? []
                    ))
                }
            }.value
            guard !Task.isCancelled else { return }
            task = nil
            loadedUntil = range.upperBound
            for (level, section) in found {
                var merged = features[level] ?? RoadFeatures()
                merged.zones += section.zones
                merged.signals += section.signals
                merged.stacked += section.stacked
                merged.exitNodes = section.exitNodes
                features[level] = merged
            }
            update(progress: progress)
        }
    }
}

extension RouteGeometry {
    /// 路線的一段，略去幾乎在同一直線上的點以縮短查詢。
    func path(in range: ClosedRange<Double>, tolerance: Double = 5) -> [CLLocationCoordinate2D] {
        guard let first = coordinate(at: range.lowerBound), let last = coordinate(at: range.upperBound) else { return [] }
        let inner = coordinates(between: range.lowerBound, and: range.upperBound)
        return Self.simplified([first] + inner + [last], tolerance: tolerance)
    }

    private static func simplified(
        _ points: [CLLocationCoordinate2D],
        tolerance: Double
    ) -> [CLLocationCoordinate2D] {
        guard points.count > 2 else { return points }
        var keep = Set([0, points.count - 1])
        var pending = [(0, points.count - 1)]
        while let (start, end) = pending.popLast() {
            guard end - start > 1 else { continue }
            var farthest = (index: start, distance: 0.0)
            for index in (start + 1)..<end {
                let distance = points[index].distance(toSegmentFrom: points[start], to: points[end])
                if distance > farthest.distance { farthest = (index, distance) }
            }
            guard farthest.distance > tolerance else { continue }
            keep.insert(farthest.index)
            pending += [(start, farthest.index), (farthest.index, end)]
        }
        return keep.sorted().map { points[$0] }
    }
}
