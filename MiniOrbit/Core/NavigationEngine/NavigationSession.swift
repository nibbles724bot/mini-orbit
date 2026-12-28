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
    var isMuted = false {
        didSet { if isMuted { voice.stop() } }
    }

    @ObservationIgnored let simulator: DriveSimulator
    @ObservationIgnored private let location: LocationEngine
    @ObservationIgnored private let router: RouteProviding
    @ObservationIgnored private let voice: SpeechOutput
    @ObservationIgnored private var tracker: NavigationTracker?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var nextReroute = Date.distantPast

    private static let rerouteInterval: TimeInterval = 10

    var isActive: Bool { phase == .navigating || phase == .rerouting }
    var isDriving: Bool { phase.isDriving }
    var selectedRoute: RoutePlan? { routes.first { $0.id == selectedRouteID } }

    init(location: LocationEngine, router: RouteProviding, voice: SpeechOutput) {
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
        if simulated { simulate(SimulatedTrack(route: route)) }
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
        voice.stop()
        endDrive()
        location.endSimulation()
        phase = .idle
        destination = nil
        routes = []
        selectedRouteID = nil
        guidance = nil
        message = nil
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
        phase = .navigating
        message = nil
        follow(route)
        location.setNavigating(true)
        say("開始導航")
    }

    private func follow(_ route: RoutePlan) {
        routes = [route]
        selectedRouteID = route.id
        let tracker = NavigationTracker(route: route)
        self.tracker = tracker
        guidance = tracker.guidance
    }

    private func endDrive() {
        tracker = nil
        simulator.stop()
        location.setNavigating(false)
    }

    private func locationChanged(_ update: CLLocation) {
        guard phase == .navigating, let event = tracker?.update(update) else {
            if phase == .navigating { guidance = tracker?.guidance }
            return
        }
        guidance = tracker?.guidance
        switch event {
        case .announce(let text):
            say(text)
        case .offRoute:
            if update.timestamp >= nextReroute { reroute(from: update) }
        case .arrived:
            phase = .arrived
            endDrive()
            say("已抵達目的地")
        }
    }

    private func reroute(from update: CLLocation) {
        guard let destination else { return }
        phase = .rerouting
        nextReroute = update.timestamp.addingTimeInterval(Self.rerouteInterval)
        task = Task {
            let route = (try? await router.routes(from: update.coordinate, to: destination.coordinate))?.first
            guard !Task.isCancelled else { return }
            phase = .navigating
            if let route {
                message = nil
                follow(route)
                say("已重新規劃路線")
            } else {
                message = "暫時無法重新規劃，將自動重試"
            }
        }
    }

    private func say(_ text: String) {
        if !isMuted { voice.speak(text) }
    }
}
