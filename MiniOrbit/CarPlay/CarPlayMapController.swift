import CarPlay
import Observation
import SwiftUI

/// 車機主畫面：地圖、按鈕、搜尋入口，並把共用狀態的變化反映到 CPMapTemplate。
@MainActor
final class CarPlayMapController: NSObject {
    let mapViewController: UIViewController
    let template = CPMapTemplate()

    private let interface: CPInterfaceController?
    private let navigation: NavigationSession
    private let location: LocationEngine
    private let favorites: FavoritesStore
    private let map = MapModel()
    private let manager: CarPlayNavigationManager
    private var search: CarPlaySearch?
    private var hasPushedTemplate = false
    private var showsProblem = false
    private var isObserving = false
    private var shownPhase: NavigationSession.Phase?
    private var shownMute: Bool?
    private var shownLevelChoice: String?
    private var hasCentered = false
    private var lastPan = CGPoint.zero

    init(interface: CPInterfaceController?, navigation: NavigationSession, location: LocationEngine, favorites: FavoritesStore) {
        self.interface = interface
        self.navigation = navigation
        self.location = location
        self.favorites = favorites
        manager = CarPlayNavigationManager(template: template, navigation: navigation)
        mapViewController = UIHostingController(
            rootView: CarPlayMapView(map: map, navigation: navigation, location: location)
        )
        super.init()
        template.mapDelegate = self
        template.mapButtons = [
            mapButton("location.fill") { $0.recenter() },
            mapButton("plus.magnifyingglass") { $0.map.camera?(.zoom(0.5)) },
            mapButton("minus.magnifyingglass") { $0.map.camera?(.zoom(2)) },
            // 沒有觸控螢幕的車款靠平移介面移動地圖。
            mapButton("arrow.up.and.down.and.arrow.left.and.right") { $0.template.showPanningInterface(animated: true) },
        ]
    }

    func start() {
        interface?.setRootTemplate(template, animated: false, completion: nil)
        isObserving = true
        observe()
    }

    func stop() {
        isObserving = false
        manager.detach()
    }

    /// 任何讀取過的狀態改變時重新執行。
    private func observe() {
        guard isObserving else { return }
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func update() {
        let phase = navigation.phase
        let isMuted = navigation.isMuted
        template.guidanceBackgroundColor = AppSettings.shared.theme.palette.banner
        if !hasCentered, location.current != nil {
            hasCentered = true
            if phase == .idle { map.tracking = .follow }
        }
        let levelChoice = navigation.road.isStacked ? (navigation.road.level == .elevated ? "平面" : "高架") : nil
        if phase != shownPhase || isMuted != shownMute || levelChoice != shownLevelChoice {
            let previous = shownPhase
            shownPhase = phase
            shownMute = isMuted
            shownLevelChoice = levelChoice
            updateBarButtons(phase, isMuted: isMuted)
            if phase != previous { phaseChanged(from: previous, to: phase) }
        }
        manager.update()
    }

    private func phaseChanged(from previous: NavigationSession.Phase?, to phase: NavigationSession.Phase) {
        let wasDriving = previous?.isDriving ?? false
        if phase.isDriving, !wasDriving {
            template.dismissPanningInterface(animated: true)
            map.beginDriving()
        } else if !phase.isDriving, wasDriving {
            map.endDriving(hasLocation: location.current != nil)
        }

        // 例如在手機上重試成功後，車機的錯誤提示就不該留著。
        if showsProblem {
            showsProblem = false
            interface?.dismissTemplate(animated: true, completion: nil)
        }
        if phase != .idle { returnToMap() }
        guard phase == .preview else { return }
        if navigation.routes.isEmpty {
            showProblem(navigation.message ?? "找不到路線")
        } else {
            map.fit(navigation.routes.flatMap(\.geometry.coordinates))
        }
    }

    private func updateBarButtons(_ phase: NavigationSession.Phase, isMuted: Bool) {
        switch phase {
        case .idle:
            template.leadingNavigationBarButtons = [
                CPBarButton(title: "搜尋") { [weak self] _ in self?.openSearch() },
            ]
            template.trailingNavigationBarButtons = [
                CPBarButton(title: "常用") { [weak self] _ in self?.openFavorites() },
            ]
        case .planning, .preview:
            template.leadingNavigationBarButtons = [stopButton("取消")]
            template.trailingNavigationBarButtons = []
        case .navigating, .rerouting:
            template.leadingNavigationBarButtons = [stopButton("結束")]
            template.trailingNavigationBarButtons = [
                CPBarButton(title: isMuted ? "開啟語音" : "靜音") { [weak self] _ in
                    self?.navigation.isMuted.toggle()
                },
            ]
            if let title = shownLevelChoice {
                template.trailingNavigationBarButtons.append(CPBarButton(title: title) { [weak self] _ in
                    self?.navigation.road.choose(title == "高架" ? .elevated : .ground)
                })
            }
        case .arrived:
            template.leadingNavigationBarButtons = [stopButton("完成")]
            template.trailingNavigationBarButtons = []
        }
    }

    private func stopButton(_ title: String) -> CPBarButton {
        CPBarButton(title: title) { [weak self] _ in self?.navigation.stop() }
    }

    private func mapButton(_ symbol: String, action: @escaping (CarPlayMapController) -> Void) -> CPMapButton {
        let button = CPMapButton { [weak self] _ in
            if let self { action(self) }
        }
        button.image = UIImage(systemName: symbol)
        return button
    }

    private func recenter() {
        if navigation.isDriving {
            map.tracking = map.tracking == .heading ? .follow : .heading
        } else if location.access != .granted {
            showProblem("請在 iPhone 上允許 Mini Orbit 使用位置")
        } else {
            map.tracking = map.tracking.next
        }
    }

    private func showProblem(_ text: String) {
        // CarPlay 同時只能顯示一個提示。
        guard !showsProblem else { return }
        showsProblem = true
        let action = CPAlertAction(title: "好", style: .default) { [weak self] _ in
            guard let self else { return }
            self.showsProblem = false
            self.interface?.dismissTemplate(animated: true, completion: nil)
            if self.navigation.phase == .preview, self.navigation.routes.isEmpty { self.navigation.stop() }
        }
        interface?.presentTemplate(
            CPAlertTemplate(titleVariants: [text], actions: [action]),
            animated: true,
            completion: nil
        )
    }

    private func openSearch() {
        let search = CarPlaySearch(region: { [weak self] in self?.map.visibleRegion }) { [weak self] place in
            self?.navigation.plan(to: place)
        }
        self.search = search
        push(search.template)
    }

    private func openFavorites() {
        // 車機會限制清單長度，先保留地點與最近目的地，再用剩下的額度放路線。
        let limit = Int(CPListTemplate.maximumItemCount)
        let places = favorites.places.prefix(limit).map { saved in
            listItem(saved.name, detail: saved.address, symbol: "star.fill") { $0.navigation.plan(to: saved.place) }
        }
        let recents = favorites.unsavedRecents.prefix(max(limit - places.count, 0)).map { saved in
            listItem(saved.name, detail: saved.address, symbol: "clock") { $0.navigation.plan(to: saved.place) }
        }
        let routes = favorites.routes.prefix(max(limit - places.count - recents.count, 0)).map { route in
            listItem(
                route.name,
                detail: DurationText.string(seconds: route.travelTime),
                symbol: "bookmark.fill"
            ) { $0.navigation.plan(using: route.plan, to: route.destination.place) }
        }
        let list = CPListTemplate(title: "常用", sections: [
            CPListSection(items: places, header: "常用地點", sectionIndexTitle: nil),
            CPListSection(items: recents, header: "最近目的地", sectionIndexTitle: nil),
            CPListSection(items: routes, header: "最愛路線", sectionIndexTitle: nil),
        ].filter { !$0.items.isEmpty })
        list.emptyViewTitleVariants = ["還沒有常用地點"]
        list.emptyViewSubtitleVariants = ["請在 iPhone 上加入"]
        push(list)
    }

    private func listItem(
        _ title: String,
        detail: String,
        symbol: String,
        action: @escaping (CarPlayMapController) -> Void
    ) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: symbol))
        item.handler = { [weak self] _, completion in
            if let self { action(self) }
            completion()
        }
        return item
    }

    private func push(_ template: CPTemplate) {
        hasPushedTemplate = true
        interface?.pushTemplate(template, animated: true, completion: nil)
    }

    private func returnToMap() {
        guard hasPushedTemplate else { return }
        hasPushedTemplate = false
        search = nil
        interface?.popToRootTemplate(animated: true, completion: nil)
    }
}

extension CarPlayMapController: @preconcurrency CPMapTemplateDelegate {
    func mapTemplate(_ template: CPMapTemplate, selectedPreviewFor trip: CPTrip, using choice: CPRouteChoice) {
        guard let route = manager.route(for: choice) else { return }
        navigation.select(route)
        manager.showEstimates(for: route)
    }

    func mapTemplate(_ template: CPMapTemplate, startedTrip trip: CPTrip, using choice: CPRouteChoice) {
        if let route = manager.route(for: choice) { navigation.select(route) }
        navigation.start(simulated: false)
    }

    func mapTemplate(_ template: CPMapTemplate, displayStyleFor maneuver: CPManeuver) -> CPManeuverDisplayStyle {
        maneuver === manager.laneManeuver ? .symbolOnly : []
    }

    func mapTemplate(_ template: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        let step = 80.0
        var offset = CGSize.zero
        if direction.contains(.left) { offset.width += step }
        if direction.contains(.right) { offset.width -= step }
        if direction.contains(.up) { offset.height += step }
        if direction.contains(.down) { offset.height -= step }
        map.camera?(.drag(offset))
    }

    func mapTemplateDidBeginPanGesture(_ template: CPMapTemplate) {
        lastPan = .zero
    }

    func mapTemplate(
        _ template: CPMapTemplate,
        didUpdatePanGestureWithTranslation translation: CGPoint,
        velocity: CGPoint
    ) {
        // translation 從手勢開始累計，因此只套用這次的差值。
        map.camera?(.drag(CGSize(width: translation.x - lastPan.x, height: translation.y - lastPan.y)))
        lastPan = translation
    }
}
