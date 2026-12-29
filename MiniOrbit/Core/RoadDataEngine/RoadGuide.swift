import CoreLocation
import Observation

/// 行駛時的速限、紅綠燈與測速照相。分段載入，長途路線不必一次查完；查不到時安靜地不顯示。
@MainActor
@Observable
final class RoadGuide {
    private(set) var limit: Int?
    /// 目前速限是推定值。
    private(set) var isLimitEstimated = false
    /// 目前路段上下層重疊且無法自動判斷，介面應提供切換鈕。
    private(set) var isStacked = false
    private(set) var level = RoadLevel.automatic
    private(set) var signals: [RoadSignal] = []
    /// 匝道與交流道的叉路。
    private(set) var forks: [RoadFork] = []
    /// 路線上、與目前層級相符的測速照相。
    private(set) var cameras: [RouteCamera] = []
    /// 已進入語音提醒範圍的測速照相。
    private(set) var nextCamera: RouteCamera?

    @ObservationIgnored var isEnabled: () -> Bool = { true }
    @ObservationIgnored var warnsOfCameras: () -> Bool = { true }
    @ObservationIgnored var warnsOfSpeeding: () -> Bool = { true }
    @ObservationIgnored private var speedingSince: Date?
    @ObservationIgnored private var hasWarnedOfSpeed = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private let provider: RoadDataProviding?
    @ObservationIgnored private let cameraProvider: SpeedCameraProviding?
    @ObservationIgnored private var allCameras: [RouteCamera] = []
    @ObservationIgnored private var cameraTask: Task<Void, Never>?
    /// 重新規劃後仍記得，避免同一支重複播報。
    @ObservationIgnored private var announced: [SpeedCamera] = []
    @ObservationIgnored private var geometry: RouteGeometry?
    /// 每種層級都先算好，切換時立即生效。
    @ObservationIgnored private var features: [RoadLevel: RoadFeatures] = [:]
    @ObservationIgnored private var loadedUntil = 0.0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var retryAfter = Date.distantPast
    @ObservationIgnored private var progress = 0.0
    /// 轉彎的位置；兩個轉彎之間視為同一條路。
    @ObservationIgnored private var turns: [Double] = []

    private static let sectionLength = 10_000.0
    private static let lookahead = 4_000.0
    private static let retryInterval: TimeInterval = 30
    /// 超過速限這麼多並持續一段時間才播報，避免超車或速限剛改變時一直提醒。
    private static let speedTolerance = 10.0
    private static let speedingDuration: TimeInterval = 5

    init(provider: RoadDataProviding?, cameras: SpeedCameraProviding? = nil) {
        self.provider = provider
        cameraProvider = cameras
    }

    /// `progress` 是目前所在里程，從路線中途出發時不必查詢已經過去的部分。
    func follow(_ route: RoutePlan, from progress: Double = 0) {
        reset()
        geometry = route.geometry
        turns = route.steps.map(\.position)
        update(progress: progress)
        loadCameras(on: route.geometry)
    }

    func stop() {
        reset()
        announced = []
        hasWarnedOfSpeed = false
    }

    private func reset() {
        speedingSince = nil
        failures = 0
        task?.cancel()
        cameraTask?.cancel()
        cameraTask = nil
        allCameras = []
        cameras = []
        nextCamera = nil
        task = nil
        geometry = nil
        features = [:]
        signals = []
        forks = []
        isStacked = false
        level = .automatic
        limit = nil
        isLimitEstimated = false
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
        if forks != current.forks { forks = current.forks }
        let zone = current.zones.last { $0.range.contains(progress) }
        updateCameras(current)
        isLimitEstimated = zone?.isEstimated ?? false
        limit = isLimitEstimated ? cameraLimitOnThisRoad() ?? zone?.limit : zone?.limit
        loadIfNeeded()
    }

    /// 轉彎或叉路前的車道提示；圖資沒有標示時為 nil。
    func laneHint(at position: Double, for turn: Turn) -> LaneHint? {
        // 標線畫在路口前的一段，太靠近路口的取樣可能已算進下一條路。
        let zone = features[level]?.laneZones.last {
            $0.range.lowerBound <= position - 20 && $0.range.upperBound >= position - 45
        }
        return zone.flatMap { LaneHint($0.lanes, for: turn) }
    }

    /// 轉彎處若有紅綠燈，回傳它是前方第幾個。
    func signalNumber(at position: Double) -> Int? {
        let ahead = signals.filter { $0.position > progress && $0.position <= position + 35 }
        guard let last = ahead.last, last.position >= position - 35 else { return nil }
        return ahead.count
    }

    /// 進入提醒範圍時回傳要播報的內容，同一支只會有一次。
    func takeCameraAlert() -> String? {
        guard let nextCamera, !announced.contains(nextCamera.camera) else { return nil }
        announced.append(nextCamera.camera)
        let kind = nextCamera.camera.isAverage ? "區間測速" : "測速照相"
        guard let cameraLimit = nextCamera.camera.limit else { return "前方\(kind)" }
        // 與圖資明確標示的速限差太多，可能是匝道或另一條路的，提醒但不報速限。
        let zone = features[level]?.zones.last { $0.range.contains(nextCamera.position) }
        if let zone, !zone.isEstimated, abs(zone.limit - cameraLimit) >= 20 { return "前方\(kind)" }
        return "前方\(kind)，速限\(cameraLimit)"
    }

    /// 持續超速時回傳要播報的內容。降到速限以下之前只提醒一次；推定的速限不提醒。
    func takeSpeedAlert(speed: Double, at date: Date) -> String? {
        guard let limit, !isLimitEstimated, warnsOfSpeeding() else {
            speedingSince = nil
            return nil
        }
        let excess = speed * 3.6 - Double(limit)
        if excess <= 0 { hasWarnedOfSpeed = false }
        guard excess > Self.speedTolerance else {
            speedingSince = nil
            return nil
        }
        let since = speedingSince ?? date
        speedingSince = since
        guard !hasWarnedOfSpeed, date.timeIntervalSince(since) >= Self.speedingDuration else { return nil }
        hasWarnedOfSpeed = true
        return "已超速，速限\(limit)"
    }

    /// 警政署的速限比推定值可靠，同一條路上有測速照相時改用它的速限。
    private func cameraLimitOnThisRoad() -> Int? {
        let start = turns.last { $0 <= progress } ?? 0
        let end = turns.first { $0 > progress } ?? .infinity
        return cameras
            .filter { !$0.camera.isElevated && $0.camera.limit != nil && (start...end).contains($0.position) }
            .min { abs($0.position - progress) < abs($1.position - progress) }?
            .camera.limit
    }

    private func updateCameras(_ features: RoadFeatures) {
        let visible = allCameras.filter { isRelevant($0, features) }
        if cameras != visible { cameras = visible }
        let next = visible.first { $0.position > progress }
            .flatMap { $0.position - progress <= Self.warningDistance(for: $0.camera) ? $0 : nil }
        if nextCamera != next { nextCamera = next }
    }

    /// 只排除能確定在另一層道路上的測速照相，其餘一律提醒。
    private func isRelevant(_ item: RouteCamera, _ features: RoadFeatures) -> Bool {
        if item.camera.isElevated {
            return !features.ground.contains { $0.contains(item.position) }
        }
        guard features.elevated.contains(where: { $0.contains(item.position) }),
              let cameraLimit = item.camera.limit,
              let roadLimit = features.zones.last(where: { $0.range.contains(item.position) })?.limit else { return true }
        // 人在高架上，而這支的速限明顯低於高架速限，屬於下方的平面道路。
        return roadLimit - cameraLimit < 20
    }

    /// 高速道路需要更早提醒。
    private static func warningDistance(for camera: SpeedCamera) -> Double {
        (camera.limit ?? 0) >= 80 ? 1000 : 500
    }

    private func loadCameras(on geometry: RouteGeometry) {
        guard let cameraProvider, warnsOfCameras() else { return }
        cameraTask = Task {
            while !Task.isCancelled {
                if let all = await cameraProvider.cameras() {
                    let found = await Task.detached { CameraMatcher.cameras(all, on: geometry) }.value
                    guard !Task.isCancelled else { return }
                    allCameras = found
                    update(progress: progress)
                    return
                }
                try? await Task.sleep(for: .seconds(Self.retryInterval))
            }
        }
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
                // 公開伺服器忙線時逐步拉長間隔，最多 8 分鐘。
                retryAfter = .now.addingTimeInterval(Self.retryInterval * pow(2, Double(min(failures, 4))))
                failures += 1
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
            failures = 0
            loadedUntil = range.upperBound
            for (level, section) in found {
                var merged = features[level] ?? RoadFeatures()
                merged.zones += section.zones
                merged.signals += section.signals
                merged.forks += section.forks
                merged.laneZones += section.laneZones
                merged.stacked += section.stacked
                merged.elevated += section.elevated
                merged.ground += section.ground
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
