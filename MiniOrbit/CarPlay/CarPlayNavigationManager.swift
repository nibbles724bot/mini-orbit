import CarPlay
import MapKit

/// 把 NavigationSession 轉成 CarPlay 的路線預覽、導航階段與轉彎資訊。
@MainActor
final class CarPlayNavigationManager {
    private let template: CPMapTemplate
    private let navigation: NavigationSession

    private(set) var session: CPNavigationSession?
    private(set) var maneuver: CPManeuver?
    private var previewedRoutes: [RoutePlan.ID] = []
    private var previewTrip: CPTrip?
    private var trip: CPTrip?
    private var tripRoute: RoutePlan.ID?
    private(set) var laneManeuver: CPManeuver?
    private var shown: Content?
    private var isPaused = false
    private var showsArrival = false

    /// 轉彎卡片的內容；相同時只更新距離。
    private struct Content: Equatable {
        let stepIndex: Int
        let instruction: String
        let followUp: RouteStep?
        let lanes: LaneHint?
        let signalNumber: Int?
    }

    init(template: CPMapTemplate, navigation: NavigationSession) {
        self.template = template
        self.navigation = navigation
    }

    func update() {
        let routes = navigation.routes
        let phase = navigation.phase

        if phase == .preview, !routes.isEmpty {
            showPreview(routes)
        } else {
            hidePreview()
        }

        switch phase {
        case .idle, .planning, .preview:
            endSession { $0.cancelTrip() }
        case .navigating:
            showGuidance()
        case .rerouting:
            guard !isPaused else { return }
            isPaused = true
            session?.pauseTrip(for: .rerouting, description: "重新規劃路線中")
        case .arrived:
            endSession { $0.finishTrip() }
        }
        showArrival(phase == .arrived)
    }

    func detach() {
        hidePreview()
        endSession { $0.cancelTrip() }
    }

    func route(for choice: CPRouteChoice) -> RoutePlan? {
        navigation.routes.first { $0.id == choice.userInfo as? RoutePlan.ID }
    }

    // MARK: 預覽

    private func showPreview(_ routes: [RoutePlan]) {
        guard routes.map(\.id) != previewedRoutes, let trip = makeTrip(routes) else { return }
        previewedRoutes = routes.map(\.id)
        previewTrip = trip
        template.showTripPreviews([trip], textConfiguration: CPTripPreviewTextConfiguration(
            startButtonTitle: "開始導航",
            additionalRoutesButtonTitle: "其他路線",
            overviewButtonTitle: "路線總覽"
        ))
        if let first = routes.first { showEstimates(for: first) }
    }

    /// 預覽中切換路線時，下方的時間與距離也要跟著換。
    func showEstimates(for route: RoutePlan) {
        guard let previewTrip else { return }
        template.updateEstimates(
            Self.estimates(distance: route.geometry.length, time: route.travelTime),
            for: previewTrip
        )
    }

    private func hidePreview() {
        guard !previewedRoutes.isEmpty else { return }
        previewedRoutes = []
        previewTrip = nil
        template.hideTripPreviews()
    }

    private func makeTrip(_ routes: [RoutePlan]) -> CPTrip? {
        guard let destination = navigation.destination,
              let origin = routes.first?.geometry.coordinates.first else { return nil }
        let end = MKMapItem(placemark: MKPlacemark(coordinate: destination.coordinate))
        end.name = destination.name
        let choices = routes.map { route in
            let time = DurationText.string(seconds: route.travelTime)
            let distance = DistanceText.string(meters: route.geometry.length)
            let choice = CPRouteChoice(
                summaryVariants: ["\(time) · \(distance)", time],
                additionalInformationVariants: [route.summary],
                selectionSummaryVariants: ["\(time) · \(distance)", time]
            )
            choice.userInfo = route.id
            return choice
        }
        return CPTrip(
            origin: MKMapItem(placemark: MKPlacemark(coordinate: origin)),
            destination: end,
            routeChoices: choices
        )
    }

    // MARK: 行駛

    private func showGuidance() {
        guard let route = navigation.selectedRoute, let guidance = navigation.guidance else { return }

        // 重新規劃後（不論是否取得新路線）以新的階段接續。
        if isPaused || route.id != tripRoute { endSession { $0.cancelTrip() } }
        if session == nil {
            guard let trip = makeTrip([route]) else { return }
            self.trip = trip
            tripRoute = route.id
            session = template.startNavigationSession(for: trip)
        }

        let speed = guidance.remainingTime > 0 ? guidance.remainingDistance / guidance.remainingTime : 0
        let toManeuver = Self.estimates(
            distance: guidance.distanceToManeuver,
            time: speed > 0 ? guidance.distanceToManeuver / speed : 0
        )
        let content = Content(
            stepIndex: guidance.stepIndex,
            instruction: guidance.instruction,
            followUp: guidance.followUp,
            lanes: navigation.laneHint,
            signalNumber: navigation.signalNumber
        )
        if content != shown {
            shown = content
            let next = Self.makeManeuver(guidance.instruction, turn: guidance.turn, signalNumber: content.signalNumber)
            next.initialTravelEstimates = toManeuver
            maneuver = next
            let second = guidance.followUp.map { Self.makeManeuver($0.instruction, turn: $0.turn) }
            // 系統規定車道要放在第二個，此時「接著」的轉彎往後排。
            laneManeuver = content.lanes.map { Self.makeLaneManeuver($0) }
            session?.upcomingManeuvers = [next] + [laneManeuver, second].compactMap { $0 }
        }
        if let maneuver { session?.updateEstimates(toManeuver, for: maneuver) }
        if let trip {
            template.updateEstimates(
                Self.estimates(distance: guidance.remainingDistance, time: guidance.remainingTime),
                for: trip
            )
        }
    }

    private func endSession(_ end: (CPNavigationSession) -> Void) {
        if let session { end(session) }
        session = nil
        maneuver = nil
        laneManeuver = nil
        shown = nil
        trip = nil
        tripRoute = nil
        isPaused = false
    }

    private func showArrival(_ visible: Bool) {
        guard visible != showsArrival else { return }
        showsArrival = visible
        guard visible else {
            template.dismissNavigationAlert(animated: true) { _ in }
            return
        }
        template.present(
            navigationAlert: CPNavigationAlert(
                titleVariants: ["已抵達目的地"],
                subtitleVariants: [navigation.destination?.name ?? ""],
                image: nil,
                primaryAction: CPAlertAction(title: "完成", style: .default) { [weak self] _ in
                    self?.navigation.stop()
                },
                secondaryAction: nil,
                duration: 0
            ),
            animated: true
        )
    }

    private static func makeManeuver(_ instruction: String, turn: Turn, signalNumber: Int? = nil) -> CPManeuver {
        let maneuver = CPManeuver()
        let short = InstructionText(instruction).short
        let plain = short.count < instruction.count ? [instruction, short] : [instruction]
        // 系統會用第一個放得下的。
        maneuver.instructionVariants = (signalNumber.map { number in
            plain.map { "在第 \(number) 個紅綠燈，\($0)" }
        } ?? []) + plain
        maneuver.symbolImage = (turn.forkImage ?? UIImage(systemName: turn.symbol))?
            .withTintColor(.white, renderingMode: .alwaysOriginal)
        return maneuver
    }

    /// 只有圖、沒有文字；`CarPlayMapController` 會讓系統以純圖示顯示。
    private static func makeLaneManeuver(_ hint: LaneHint) -> CPManeuver {
        let maneuver = CPManeuver()
        let image = LaneImage.draw(hint)
        maneuver.symbolSet = CPImageSet(lightContentImage: image, darkContentImage: image)
        maneuver.instructionVariants = []
        return maneuver
    }

    private static func estimates(distance: Double, time: TimeInterval) -> CPTravelEstimates {
        let meters = Measurement(value: max(distance, 0), unit: UnitLength.meters)
        return CPTravelEstimates(
            distanceRemaining: distance >= 1000 ? meters.converted(to: .kilometers) : meters,
            timeRemaining: max(time, 0)
        )
    }
}
