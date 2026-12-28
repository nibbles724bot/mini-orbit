import CoreLocation
import Observation

/// 一趟導航的流程：規劃 → 預覽 → 行駛（含重新規劃）→ 抵達。
/// iPhone 畫面與之後的 CarPlay 都讀取同一個 session。
@MainActor
@Observable
final class NavigationSession {
    enum Phase {
        case idle, planning, preview, navigating, rerouting, arrived

        /// 地圖應顯示車輛並跟隨的階段。
        var isDriving: Bool { self == .navigating || self == .rerouting || self == .arrived }
    }

    private(set) var phase = Phase.idle
    private(set) var destination: Place?
    private(set) var routes: [RoutePlan] = []
    private(set) var selectedRouteID: RoutePlan.ID?
    private(set) var guidance: Guidance?
    private(set) var message: String?
    /// 地圖上的車輛位置。在路線上時貼齊路線，避免 GPS 漂移造成抖動。
    private(set) var vehicle: CLLocation?
    var isMuted = false {
        didSet {
            if isMuted { voice.stop() }
            onMuteChange?(isMuted)
        }
    }
    /// 收不到 GPS，目前位置是依車速推估的。
    private(set) var isCoasting = false
    @ObservationIgnored var onMuteChange: ((Bool) -> Void)?
    /// 實際開始導航（不含模擬）時回報目的地。
    @ObservationIgnored var onStart: ((Place) -> Void)?

    @ObservationIgnored let simulator: DriveSimulator
    @ObservationIgnored let road: RoadGuide
    @ObservationIgnored private let location: LocationEngine
    @ObservationIgnored private let router: RouteProviding
    @ObservationIgnored private let voice: SpeechOutput
    @ObservationIgnored private var tracker: NavigationTracker?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var nextReroute = Date.distantPast

    @ObservationIgnored private var failedReroutes = 0
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private let rerouteTimeout: TimeInterval
    @ObservationIgnored private var coastTask: Task<Void, Never>?
    @ObservationIgnored private var lastFix: (date: Date, progress: Double, speed: Double)?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var nextRefresh = Date.distantFuture

    /// 超過 3 秒沒有可用的位置才推估；雪山隧道約需 10 分鐘，上限留到 15 分鐘。
    private static let coastRange: ClosedRange<TimeInterval> = 3...900
    /// 低於此速度可能是停車或塞車，不推估。
    private static let minCoastSpeed = 5.0
    private static let refreshInterval: TimeInterval = 300

    private static let arrowDistance = 1500.0
    private static let detailDistance = 700.0
    private static let rerouteInterval: TimeInterval = 10
    private static let maxRerouteInterval: TimeInterval = 60

    var isActive: Bool { phase == .navigating || phase == .rerouting }
    var isDriving: Bool { phase.isDriving }
    /// 要在地圖上畫出箭頭的位置；還很遠時不畫。
    var arrowPosition: Double? {
        guard phase == .navigating, let guidance, guidance.distanceToManeuver <= Self.arrowDistance else { return nil }
        return guidance.maneuverPosition
    }
    /// 接近轉彎時的車道提示。
    var laneHint: LaneHint? {
        guard phase == .navigating, let guidance, let position = guidance.maneuverPosition,
              guidance.distanceToManeuver <= Self.detailDistance else { return nil }
        return road.laneHint(at: position, for: guidance.turn)
    }
    /// 在前方第幾個紅綠燈轉彎。太多個時數不清楚，不提示。
    var signalNumber: Int? {
        guard phase == .navigating, let guidance, let position = guidance.maneuverPosition,
              guidance.distanceToManeuver <= Self.detailDistance,
              [.left, .right, .uTurn].contains(guidance.turn),
              let number = road.signalNumber(at: position), number <= 4 else { return nil }
        return number
    }
    var selectedRoute: RoutePlan? { routes.first { $0.id == selectedRouteID } }

    init(
        location: LocationEngine,
        router: RouteProviding,
        voice: SpeechOutput,
        road: RoadGuide? = nil,
        rerouteTimeout: TimeInterval = 20
    ) {
        self.rerouteTimeout = rerouteTimeout
        self.road = road ?? RoadGuide(provider: nil)
        self.location = location
        self.router = router
        self.voice = voice
        simulator = DriveSimulator(location: location)
        location.onUpdate = { [weak self] in self?.locationChanged($0) }
    }

    func plan(to place: Place) {
        stop()
        destination = place
        guard let origin = location.current?.coordinate else {
            phase = .preview
            message = "還沒取得目前位置，請確認定位權限後再試一次"
            return
        }
        loadRoutes(from: origin, to: place) { _ in }
    }

    /// 沿用先前儲存的路線。不在路線附近時改為規劃到同一個目的地。
    func plan(using route: RoutePlan, to place: Place) {
        guard let origin = location.liveLocation?.coordinate,
              route.geometry.isNear(origin) else {
            plan(to: place)
            if phase == .planning { message = "目前不在這條路線附近，已改為重新規劃" }
            return
        }
        stop()
        destination = place
        routes = [route]
        selectedRouteID = route.id
        phase = .preview
    }

    func select(_ route: RoutePlan) {
        guard phase == .preview else { return }
        selectedRouteID = route.id
    }

    func start(simulated: Bool) {
        guard phase == .preview, let route = selectedRoute else { return }
        if simulated {
            simulate(SimulatedTrack(route: route))
        } else if let destination {
            onStart?(destination)
        }
        begin(route)
    }

    /// 以 GPX 軌跡當作 GPS，導航到軌跡終點。
    func replay(_ track: SimulatedTrack) {
        stop()
        let place = Place(name: "GPX 終點", address: "", coordinate: track.end)
        destination = place
        loadRoutes(from: track.start, to: place) { [weak self] route in
            self?.simulate(track)
            self?.begin(route)
        }
    }

    func stop() {
        task?.cancel()
        timeoutTask?.cancel()
        voice.stop()
        endDrive()
        location.endSimulation()
        phase = .idle
        destination = nil
        routes = []
        selectedRouteID = nil
        guidance = nil
        message = nil
        vehicle = nil
    }

    /// 重播目前的指示。
    func repeatInstruction() {
        guard phase == .navigating, let guidance else { return }
        let distance = DistanceText.string(meters: guidance.distanceToManeuver)
        say(guidance.isImminent ? guidance.instruction : "\(distance)後，\(guidance.instruction)")
    }

    private func loadRoutes(
        from origin: CLLocationCoordinate2D,
        to place: Place,
        completion: @escaping @MainActor (RoutePlan) -> Void
    ) {
        phase = .planning
        task = Task {
            let found = (try? await router.routes(from: origin, to: place.coordinate)) ?? []
            guard !Task.isCancelled else { return }
            phase = .preview
            routes = found
            selectedRouteID = found.first?.id
            if let first = found.first {
                completion(first)
            } else {
                message = "找不到路線，請檢查網路連線後再試一次"
            }
        }
    }

    private func simulate(_ track: SimulatedTrack) {
        simulator.start(track) { [weak self] in
            guard let self, self.isActive else { return }
            self.message = "模擬行駛已結束"
        }
    }

    private func begin(_ route: RoutePlan) {
        nextReroute = .distantPast
        failedReroutes = 0
        vehicle = location.current
        phase = .navigating
        message = nil
        follow(route)
        location.setNavigating(true)
        say("開始導航")
        coastTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.coast(at: .now)
            }
        }
    }

    private func follow(_ route: RoutePlan) {
        routes = [route]
        selectedRouteID = route.id
        let tracker = NavigationTracker(route: route)
        self.tracker = tracker
        guidance = tracker.guidance
        lastFix = nil
        isCoasting = false
        refreshTask?.cancel()
        nextRefresh = .distantFuture
        let here = location.current.flatMap {
            route.geometry.match($0.coordinate, in: 0...route.geometry.length, near: 0)
        }
        let isNear = (here?.offset ?? .infinity) <= NavigationTracker.joiningDistance
        road.follow(route, from: isNear ? here?.distance ?? 0 : 0)
    }

    private func endDrive() {
        tracker = nil
        coastTask?.cancel()
        refreshTask?.cancel()
        lastFix = nil
        isCoasting = false
        road.stop()
        simulator.stop()
        location.setNavigating(false)
    }

    private func locationChanged(_ update: CLLocation) {
        guard isActive else { return }
        guard phase == .navigating else {
            vehicle = update
            return
        }
        // 隧道內常只剩誤差數百公尺的基地台定位，用了車輛會亂跳。
        guard NavigationTracker.isUsable(update) else { return }
        isCoasting = false
        applyForks()
        let event = tracker?.update(update)
        guidance = tracker?.guidance
        vehicle = snapped(update)
        if let tracker, tracker.isOnRoute {
            lastFix = (.now, tracker.progress, update.speed)
            road.update(progress: tracker.progress)
            refreshTravelTimeIfNeeded(from: update)
        } else {
            lastFix = nil
        }
        if tracker?.isOnRoute == true, failedReroutes > 0 {
            // 自行開回原路線，不必再重新規劃。
            failedReroutes = 0
            message = nil
        }
        switch event {
        case nil:
            break
        case .announce(let text):
            say(text)
        case .offRoute:
            if update.timestamp >= nextReroute { reroute(from: update) }
        case .arrived:
            phase = .arrived
            let side = tracker?.destinationSide
            endDrive()
            say(side.map { "已抵達，目的地在\($0)" } ?? "已抵達目的地")
        }
        guard phase == .navigating else { return }
        if let alert = road.takeCameraAlert() { say(alert, interrupting: false) }
        if let alert = road.takeSpeedAlert(speed: update.speed, at: update.timestamp) { say(alert, interrupting: false) }
    }

    private func applyForks() {
        if tracker?.forks != road.forks { tracker?.forks = road.forks }
    }

    /// 隧道內沒有 GPS 時，依最後的車速沿路線推估位置。
    func coast(at now: Date) {
        guard phase == .navigating, !location.isSimulating, let lastFix, lastFix.speed >= Self.minCoastSpeed,
              tracker?.isOnRoute == true else { return }
        let elapsed = now.timeIntervalSince(lastFix.date)
        guard Self.coastRange.contains(elapsed) else {
            isCoasting = false
            return
        }
        applyForks()
        tracker?.coast(to: lastFix.progress + lastFix.speed * elapsed)
        guard let tracker, let coordinate = tracker.route.geometry.coordinate(at: tracker.progress) else { return }
        isCoasting = true
        guidance = tracker.guidance
        let geometry = tracker.route.geometry
        let course = geometry.coordinate(at: tracker.progress - 10)
            .flatMap { before in geometry.coordinate(at: tracker.progress + 10).map { before.bearing(to: $0) } }
        vehicle = CLLocation(
            coordinate: coordinate,
            altitude: 0,
            horizontalAccuracy: 100,
            verticalAccuracy: -1,
            course: course ?? -1,
            speed: lastFix.speed,
            timestamp: now
        )
        road.update(progress: tracker.progress)
        if let alert = road.takeCameraAlert() { say(alert, interrupting: false) }
    }

    /// 長途行駛時路況會變，定時向 MapKit 取得同一條路的最新時間。
    private func refreshTravelTimeIfNeeded(from update: CLLocation) {
        if nextRefresh == .distantFuture { nextRefresh = update.timestamp.addingTimeInterval(Self.refreshInterval) }
        guard update.timestamp >= nextRefresh, !location.isSimulating, let destination else { return }
        nextRefresh = update.timestamp.addingTimeInterval(Self.refreshInterval)
        refreshTask?.cancel()
        refreshTask = Task {
            let found = (try? await router.routes(from: update.coordinate, to: destination.coordinate)) ?? []
            guard !Task.isCancelled, phase == .navigating, let remaining = guidance?.remainingDistance else { return }
            // 長度相近才視為同一條路，其他路線的時間不能套用。
            let tolerance = max(remaining * 0.05, 200)
            guard let same = found.first(where: { abs($0.geometry.length - remaining) <= tolerance }) else { return }
            tracker?.updateRemainingTime(same.travelTime)
            guidance = tracker?.guidance
        }
    }

    private func snapped(_ update: CLLocation) -> CLLocation {
        guard let tracker, tracker.isOnRoute,
              let coordinate = tracker.route.geometry.coordinate(at: tracker.progress) else { return update }
        return CLLocation(
            coordinate: coordinate,
            altitude: update.altitude,
            horizontalAccuracy: update.horizontalAccuracy,
            verticalAccuracy: update.verticalAccuracy,
            course: update.course,
            speed: update.speed,
            timestamp: update.timestamp
        )
    }

    private func reroute(from update: CLLocation) {
        guard let destination else { return }
        phase = .rerouting
        refreshTask?.cancel()
        // 連續失敗（例如沒有網路）時逐步拉長間隔。
        let interval = Self.rerouteInterval * pow(2, Double(failedReroutes))
        nextReroute = update.timestamp.addingTimeInterval(min(interval, Self.maxRerouteInterval))
        task = Task {
            let route = (try? await router.routes(from: update.coordinate, to: destination.coordinate))?.first
            guard !Task.isCancelled else { return }
            timeoutTask?.cancel()
            if let route {
                phase = .navigating
                failedReroutes = 0
                message = nil
                follow(route)
                say("已重新規劃路線")
            } else {
                rerouteFailed()
            }
        }
        // 訊號不良時 MapKit 可能遲遲不回應，不能讓導航停在重新規劃。
        timeoutTask = Task {
            try? await Task.sleep(for: .seconds(rerouteTimeout))
            guard !Task.isCancelled, phase == .rerouting else { return }
            task?.cancel()
            rerouteFailed()
        }
    }

    private func rerouteFailed() {
        phase = .navigating
        failedReroutes += 1
        message = "暫時無法重新規劃，將自動重試"
    }

    private func say(_ text: String, interrupting: Bool = true) {
        if !isMuted { voice.speak(SpokenText.string(text), interrupting: interrupting) }
    }
}
