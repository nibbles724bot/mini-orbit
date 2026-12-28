import CoreLocation

struct Guidance: Equatable {
    /// 第幾個步驟，用來判斷是否換到下一個轉彎；nil 代表已無步驟。
    var stepIndex: Int?
    var instruction: String
    var turn: Turn
    /// 緊接在後的轉彎；距離夠遠時為 nil。
    var followUp: RouteStep?
    var distanceToManeuver: Double
    /// 下一個轉彎或叉路的里程；接著就是終點時為 nil。
    var maneuverPosition: Double?
    var remainingDistance: Double
    var remainingTime: TimeInterval

    /// 近到不需要再報距離，避免出現「0 公尺後」。
    var isImminent: Bool { distanceToManeuver < 15 }
}

/// 把一連串位置轉成導航進度與事件。不碰畫面、GPS 或網路，可完全離線測試。
struct NavigationTracker {
    enum Event: Equatable {
        case announce(String)
        case offRoute
        case arrived
    }

    static let arrivalDistance = 30.0
    private static let offRouteDistance = 40.0
    private static let offRouteFixes = 3
    /// 起點常在停車場或路外，還沒上路前給較大的容許範圍。
    static let joiningDistance = 150.0
    private static let unusableAccuracy = 100.0
    /// 兩個轉彎相距在此範圍內時一起提示，駕駛才來得及選車道。
    private static let followUpDistance = 150.0
    /// 下一個是叉路時更早一起提示，因為需要時間變換車道。
    private static let forkFollowUpDistance = 500.0
    private static let highwaySpeed = 16.0
    /// 轉彎後要直行這麼遠時先說一聲，駕駛才不會以為漏聽了。
    private static let longStretch = 3000.0
    private static let coastMargin = 60.0

    private enum Prompt: Int { case early = 1, far, middle, near }

    let route: RoutePlan
    /// 由道路圖資找到的叉路，查到後才會有。
    var forks: [RoadFork] = [] {
        didSet {
            steps = route.steps.merging(forks)
            refreshGuidance()
        }
    }
    /// 路線指示加上叉路。
    private(set) var steps: [RouteStep]
    private(set) var guidance: Guidance
    private(set) var progress = 0.0
    /// 到過的最遠里程。以此為準，逆向行駛時容許範圍才不會跟著後退。
    private var farthest = 0.0
    private(set) var hasJoined = false
    private var missedFixes = 0
    var isOnRoute: Bool { hasJoined && missedFixes == 0 }
    private var promptedStep: Double?
    private var lastPrompt = 0
    private var secondsPerMeter: Double

    /// 目的地在行進方向的哪一邊；MapKit 沒說時為 nil。
    var destinationSide: String? {
        guard let text = route.steps.last?.instruction else { return nil }
        if text.contains("右") { return "右邊" }
        return text.contains("左") ? "左邊" : nil
    }

    init(route: RoutePlan) {
        self.route = route
        steps = route.steps
        let length = route.geometry.length
        secondsPerMeter = length > 0 ? route.travelTime / length : 0
        guidance = Self.guidance(for: route, steps: route.steps, progress: 0, secondsPerMeter: secondsPerMeter)
    }

    mutating func update(_ location: CLLocation) -> Event? {
        guard Self.isUsable(location) else { return nil }

        let tolerance = max(Self.offRouteDistance, location.horizontalAccuracy)
        guard let match = match(location.coordinate, tolerance: tolerance) else {
            missedFixes += 1
            return missedFixes >= Self.offRouteFixes ? .offRoute : nil
        }
        missedFixes = 0
        if match.offset <= tolerance { hasJoined = true }
        progress = match.distance
        farthest = max(farthest, progress)
        refreshGuidance()

        if hasJoined, guidance.remainingDistance <= Self.arrivalDistance { return .arrived }
        return prompt(speed: max(location.speed, 0))
    }

    static func isUsable(_ location: CLLocation) -> Bool {
        (0...unusableAccuracy).contains(location.horizontalAccuracy)
    }

    /// 收不到 GPS 時依車速推估里程。停在下一個轉彎之前，避免在還沒到的路口轉彎。
    /// 不更新 `farthest`，訊號恢復後即使推估過頭也不會被當成偏離路線。
    mutating func coast(to distance: Double) {
        let limit = (Self.nextStep(in: steps, after: progress)?.position ?? route.geometry.length) - Self.coastMargin
        progress = max(progress, min(distance, limit))
        refreshGuidance()
    }

    /// 以最新路況更新剩餘時間。
    mutating func updateRemainingTime(_ time: TimeInterval) {
        guard guidance.remainingDistance > 0, time > 0 else { return }
        secondsPerMeter = time / guidance.remainingDistance
        refreshGuidance()
    }

    private mutating func refreshGuidance() {
        guidance = Self.guidance(for: route, steps: steps, progress: progress, secondsPerMeter: secondsPerMeter)
    }

    private func match(_ point: CLLocationCoordinate2D, tolerance: Double) -> RouteGeometry.Match? {
        let length = route.geometry.length
        let allowed = hasJoined ? tolerance : max(tolerance, Self.joiningDistance)

        // 先看目前里程附近。往回最多 50 公尺，因此逆向行駛會被判定為偏離。
        let lower = min(max(farthest - 50, 0), length)
        let window = lower...min(farthest + 1000, length)
        if let local = route.geometry.match(point, in: window, near: progress), local.offset <= allowed {
            return local
        }
        // 出隧道或抄近路後可能已在更前方。
        if let ahead = route.geometry.match(point, in: lower...length, near: progress), ahead.offset <= allowed {
            return ahead
        }
        return nil
    }

    private mutating func prompt(speed: Double) -> Event? {
        guard let step = Self.nextStep(in: steps, after: progress) else { return nil }
        if promptedStep != step.position {
            let hasPassedTurn = promptedStep.map { $0 <= progress } ?? false
            promptedStep = step.position
            lastPrompt = 0
            let distance = guidance.distanceToManeuver
            if hasPassedTurn, distance >= Self.longStretch {
                return .announce("沿目前道路行駛 \(DistanceText.string(meters: distance))")
            }
        }

        let distance = guidance.distanceToManeuver
        let prompt: Prompt
        // 叉路要先變換車道，每個階段都比一般轉彎早。
        let isFork = step.turn.isFork
        if distance <= (isFork ? max(80, speed * 6) : max(40, speed * 4)) {
            prompt = .near
        } else if distance <= (isFork ? max(300, speed * 18) : 300) {
            prompt = .middle
        } else if distance <= 1000, speed >= Self.highwaySpeed {
            prompt = .far
        } else if isFork, distance <= 2000, speed >= Self.highwaySpeed {
            prompt = .early
        } else {
            return nil
        }
        // 直接跳到較近的提示時，較遠的就不再補播。
        guard prompt.rawValue > lastPrompt else { return nil }
        lastPrompt = prompt.rawValue
        // 抵達時會另外播報。
        if prompt == .near, step.turn == .arrive { return nil }
        if prompt == .near {
            guard let next = guidance.followUp else { return .announce(step.instruction) }
            return .announce("\(step.instruction)，然後\(InstructionText(next.instruction).short)")
        }
        let spoken = max((distance / 50).rounded() * 50, 50)
        var text = "\(DistanceText.string(meters: spoken))後，\(step.instruction)"
        // 連續的叉路要一次講完，過了第一個才說就來不及了。
        if prompt == .middle, let next = guidance.followUp, next.turn.isFork { text += "，接著\(InstructionText(next.instruction).short)" }
        return .announce(text)
    }

    private static func nextStep(in steps: [RouteStep], after progress: Double) -> RouteStep? {
        steps.first { $0.position > max(progress, 1) }
    }

    private static func guidance(
        for route: RoutePlan,
        steps: [RouteStep],
        progress: Double,
        secondsPerMeter: Double
    ) -> Guidance {
        let length = route.geometry.length
        let remaining = max(length - progress, 0)
        let step = nextStep(in: steps, after: progress)
        let index = step.flatMap { steps.firstIndex(of: $0) }
        let next = index.flatMap { $0 + 1 < steps.count ? steps[$0 + 1] : nil }
        let followUp = next.flatMap { next -> RouteStep? in
            let limit = next.turn.isFork ? forkFollowUpDistance : followUpDistance
            return next.position - (step?.position ?? 0) <= limit ? next : nil
        }
        return Guidance(
            stepIndex: index,
            instruction: step?.instruction ?? "抵達目的地",
            turn: step?.turn ?? .arrive,
            followUp: followUp,
            distanceToManeuver: (step?.position ?? length) - progress,
            maneuverPosition: step.flatMap { $0.turn == .arrive ? nil : $0.position },
            remainingDistance: remaining,
            // 依剩餘里程比例估算；行駛中會定時換成 MapKit 的新估計。
            remainingTime: secondsPerMeter * remaining
        )
    }
}
