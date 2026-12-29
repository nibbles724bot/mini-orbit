import MapKit
import SwiftUI

/// 各顯示器上被介面遮住的範圍。
struct MapLayout {
    let top: CGFloat
    let bottom: CGFloat
    let bottomWithSelection: CGFloat
    let side: CGFloat
    /// 顯示整條路線或多個地點時的留白。
    let fitPadding: UIEdgeInsets
    /// 行駛時的視角範圍；nil 時與平常相同。
    var driving: Driving?

    struct Driving {
        /// 車輛在畫面上的高度比例，偏下才能看到更多前方道路。
        let vehicleHeight: CGFloat
        /// 避開面板的範圍，MapKit 的法律標示也會跟著移開。
        let left: CGFloat
        let bottom: CGFloat
    }

    func margins(isDriving: Bool, hasSelection: Bool, height: CGFloat) -> UIEdgeInsets {
        guard isDriving, let driving else {
            return UIEdgeInsets(top: top, left: side, bottom: hasSelection ? bottomWithSelection : bottom, right: side)
        }
        // 視角中心位於上下留白的正中間，由此反推上方留白。
        let center = height * driving.vehicleHeight
        return UIEdgeInsets(
            top: max(2 * center - (height - driving.bottom), top),
            left: driving.left,
            bottom: driving.bottom,
            right: side
        )
    }

    static let phone = MapLayout(
        top: 76,
        bottom: 8,
        bottomWithSelection: 130,
        side: 16,
        fitPadding: UIEdgeInsets(top: 140, left: 60, bottom: 300, right: 90),
        driving: Driving(vehicleHeight: 0.65, left: 16, bottom: 195)
    )
    /// 橫放時面板在左側。
    static let phoneLandscape = MapLayout(
        top: 8,
        bottom: 8,
        bottomWithSelection: 8,
        side: 16,
        fitPadding: UIEdgeInsets(top: 30, left: 430, bottom: 30, right: 90),
        driving: Driving(vehicleHeight: 0.65, left: 424, bottom: 75)
    )
    /// CarPlay 會用安全區域回報面板位置，只需少量留白。
    static let car = MapLayout(
        top: 8,
        bottom: 8,
        bottomWithSelection: 8,
        side: 16,
        fitPadding: UIEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
    )

    /// 四角會被圓形螢幕裁掉時，把內容收進橢圓的內接矩形。
    static func roundCar(size: CGSize) -> MapLayout {
        let inset = (1 - 1 / 2.0.squareRoot()) / 2
        let x = size.width * inset, y = size.height * inset
        return MapLayout(
            top: y,
            bottom: y,
            bottomWithSelection: y,
            side: x,
            fitPadding: UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        )
    }
}

/// 用 MKMapView（而非 SwiftUI Map），因為 CarPlay 的 CPWindow 需要 UIKit 視圖，
/// 兩邊沿用同一套視角控制。
struct MapCanvas: UIViewRepresentable {
    let model: MapModel
    let layout: MapLayout
    let theme: ThemeStyle
    let detail: MapDetail
    let showsTraffic: Bool
    // 以值傳入，讓 SwiftUI 在這些狀態改變時呼叫 updateUIView。
    let dimension: MapDimension
    let tracking: MapTracking
    let places: [Place]
    let selection: Place?
    let focus: MapModel.FocusRequest?
    let routes: [RoutePlan]
    let selectedRouteID: RoutePlan.ID?
    /// 下一個轉彎在選取路線上的里程。
    let arrowPosition: Double?
    let signals: [RoadSignal]
    let cameras: [RouteCamera]
    /// 導航中的車輛位置；nil 時顯示系統的使用者位置。
    let vehicle: CLLocation?

    func makeCoordinator() -> Coordinator { Coordinator(model: model, layout: layout, theme: theme) }

    func makeUIView(context: Context) -> MKMapView {
        let view = MKMapView()
        view.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .realistic)
        view.showsUserLocation = true
        view.showsCompass = true
        view.showsScale = true
        view.delegate = context.coordinator
        view.register(
            MKMarkerAnnotationView.self,
            forAnnotationViewWithReuseIdentifier: Coordinator.markerID
        )
        context.coordinator.observeGestures(on: view)
        let coordinator = context.coordinator
        model.camera = { [weak view, weak coordinator] command in
            if let view { coordinator?.perform(command, on: view) }
        }
        return view
    }

    func updateUIView(_ view: MKMapView, context: Context) {
        // 讓指南針與 MapKit 法律標示避開搜尋列及地點卡片。
        let isDriving = vehicle != nil
        let margins = layout.margins(isDriving: isDriving, hasSelection: selection != nil, height: view.bounds.height)
        let marginsChanged = view.layoutMargins != margins
        if marginsChanged { view.layoutMargins = margins }
        // 行駛時定位鈕已能切換方向，指南針與比例尺只會擋住道路。
        view.showsCompass = !isDriving
        view.showsScale = !isDriving

        let coordinator = context.coordinator
        coordinator.layout = layout
        coordinator.apply(theme: theme, to: view)
        coordinator.apply(detail: detail, showsTraffic: showsTraffic, isDriving: isDriving, to: view)
        coordinator.apply(places: places, to: view)
        coordinator.apply(routes: routes, selected: selectedRouteID, to: view)
        coordinator.apply(arrow: arrowPosition, on: routes.first { $0.id == selectedRouteID }, to: view)
        coordinator.apply(signals: signals, to: view)
        coordinator.apply(cameras: cameras, to: view)
        coordinator.apply(vehicle: vehicle, to: view)
        // 轉向或面板改變後立即重新對準，不等下一次定位。
        if marginsChanged { coordinator.followVehicle(on: view) }
        coordinator.apply(tracking: tracking, to: view)
        // 省電時暫時改為平面，恢復後回到使用者選擇的模式。
        coordinator.apply(dimension: detail == .full ? dimension : .flat, to: view)
        coordinator.apply(focus: focus, to: view)
        coordinator.apply(selection: selection, to: view)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        static let markerID = "place"

        private let model: MapModel
        var layout: MapLayout
        private var theme: ThemeStyle
        private var detail = MapDetail.full
        private var showsTraffic = false
        private var isDriving = false
        private var lastVehicleUpdate = Date.distantPast
        // 記住已套用的值，避免重複套用而打斷使用者手勢。
        private var appliedDimension = MapDimension.flat
        private var appliedTracking = MapTracking.none
        private var appliedPlaces: [Place] = []
        private var appliedSelection: Place?
        private var appliedFocus: UUID?
        /// 改變傾斜角會讓 MapKit 中止跟隨，動畫結束後再恢復。
        private var trackingToRestore: MapTracking?
        private var appliedSignals: [RoadSignal] = []
        private var appliedCameras: [RouteCamera] = []
        private var appliedRoutes: [RoutePlan.ID] = []
        private var appliedRouteID: RoutePlan.ID?
        private var appliedArrow: Double?
        private var arrowCoordinate: CLLocationCoordinate2D?
        private var vehicle: VehicleAnnotation?
        private var followScale = 1.0

        private var isFollowingVehicle: Bool { vehicle != nil && appliedTracking != .none }

        init(model: MapModel, layout: MapLayout, theme: ThemeStyle) {
            self.model = model
            self.layout = layout
            self.theme = theme
        }

        // MARK: 狀態 → 地圖

        func apply(theme: ThemeStyle, to view: MKMapView) {
            guard theme != self.theme else { return }
            self.theme = theme
            // 清除紀錄，讓路線以新顏色重畫。
            appliedRoutes = []
            for annotation in view.annotations {
                if let marker = view.view(for: annotation) as? MKMarkerAnnotationView, annotation is PlaceAnnotation {
                    marker.markerTintColor = theme.palette.marker
                }
            }
            if let vehicle {
                view.view(for: vehicle)?.image = VehicleAnnotation.image(color: theme.palette.route)
            }
        }

        func apply(detail: MapDetail, showsTraffic: Bool, isDriving: Bool, to view: MKMapView) {
            guard detail != self.detail || showsTraffic != self.showsTraffic || isDriving != self.isDriving else { return }
            self.isDriving = isDriving
            self.detail = detail
            self.showsTraffic = showsTraffic
            let configuration = MKStandardMapConfiguration(elevationStyle: detail == .full ? .realistic : .flat)
            configuration.showsTraffic = showsTraffic && detail != .minimal
            // 行駛時只留加油站與充電站，其他店家會干擾看路。
            if isDriving { configuration.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation, .evCharger]) }
            view.preferredConfiguration = configuration
        }

        func apply(places: [Place], to view: MKMapView) {
            guard places != appliedPlaces else { return }
            appliedPlaces = places
            appliedSelection = nil
            view.removeAnnotations(view.annotations.filter { $0 is PlaceAnnotation })
            view.addAnnotations(places.map(PlaceAnnotation.init))
        }

        func apply(tracking: MapTracking, to view: MKMapView) {
            guard tracking != appliedTracking else { return }
            appliedTracking = tracking
            trackingToRestore = nil
            if vehicle != nil {
                followVehicle(on: view)
                return
            }
            view.setUserTrackingMode(tracking.mapKitMode, animated: true)
        }

        func apply(dimension: MapDimension, to view: MKMapView) {
            guard dimension != appliedDimension else { return }
            appliedDimension = dimension
            if isFollowingVehicle {
                followVehicle(on: view)
                return
            }
            if appliedTracking != .none { trackingToRestore = appliedTracking }
            let current = view.camera
            view.setCamera(
                MKMapCamera(
                    lookingAtCenter: current.centerCoordinate,
                    fromDistance: dimension.cameraDistance(from: current.centerCoordinateDistance),
                    pitch: dimension.pitch,
                    heading: current.heading
                ),
                animated: true
            )
        }

        func apply(focus: MapModel.FocusRequest?, to view: MKMapView) {
            guard let focus, focus.id != appliedFocus else { return }
            appliedFocus = focus.id
            trackingToRestore = nil
            if focus.coordinates.count == 1, let center = focus.coordinates.first {
                view.setCamera(
                    MKMapCamera(
                        lookingAtCenter: center,
                        fromDistance: 1500,
                        pitch: appliedDimension.pitch,
                        heading: 0
                    ),
                    animated: true
                )
            } else {
                let rect = focus.coordinates.reduce(MKMapRect.null) { rect, coordinate in
                    rect.union(MKMapRect(origin: MKMapPoint(coordinate), size: MKMapSize(width: 1, height: 1)))
                }
                view.setVisibleMapRect(
                    rect,
                    edgePadding: layout.fitPadding,
                    animated: true
                )
            }
        }

        func apply(selection: Place?, to view: MKMapView) {
            guard selection != appliedSelection else { return }
            appliedSelection = selection
            if let selection {
                let match = view.annotations.first { ($0 as? PlaceAnnotation)?.place == selection }
                if let match { view.selectAnnotation(match, animated: true) }
            } else {
                view.selectedAnnotations.forEach { view.deselectAnnotation($0, animated: true) }
            }
        }

        func apply(routes: [RoutePlan], selected: RoutePlan.ID?, to view: MKMapView) {
            guard routes.map(\.id) != appliedRoutes || selected != appliedRouteID else { return }
            appliedRoutes = routes.map(\.id)
            appliedRouteID = selected
            view.removeOverlays(view.overlays)
            appliedArrow = nil
            arrowCoordinate = nil
            // 選取的路線最後加入，才會疊在其他路線上面。
            let ordered = routes.filter { $0.id != selected } + routes.filter { $0.id == selected }
            for route in ordered {
                let coordinates = route.geometry.coordinates
                if route.id == selected {
                    let casing = RouteLine(coordinates: coordinates, count: coordinates.count)
                    casing.style = .casing
                    view.addOverlay(casing, level: .aboveRoads)
                }
                let line = RouteLine(coordinates: coordinates, count: coordinates.count)
                line.style = route.id == selected ? .selected : .alternate
                view.addOverlay(line, level: .aboveRoads)
            }
        }

        func apply(arrow position: Double?, on route: RoutePlan?, to view: MKMapView) {
            guard position != appliedArrow else { return }
            appliedArrow = position
            arrowCoordinate = position.flatMap { route?.geometry.coordinate(at: $0) }
            view.removeOverlays(view.overlays.filter { $0 is ArrowLine })
            guard let position, let route else { return }
            let lines = ManeuverArrow.lines(on: route.geometry, at: position)
                .map { MKPolyline(coordinates: $0, count: $0.count) }
            guard !lines.isEmpty else { return }
            for isCasing in [true, false] {
                let arrow = ArrowLine(lines)
                arrow.isCasing = isCasing
                view.addOverlay(arrow, level: .aboveRoads)
            }
        }

        func apply(signals: [RoadSignal], to view: MKMapView) {
            guard signals != appliedSignals else { return }
            appliedSignals = signals
            view.removeAnnotations(view.annotations.filter { $0 is SignalAnnotation })
            view.addAnnotations(signals.map { SignalAnnotation(coordinate: $0.coordinate) })
        }

        func apply(cameras: [RouteCamera], to view: MKMapView) {
            guard cameras != appliedCameras else { return }
            appliedCameras = cameras
            view.removeAnnotations(view.annotations.filter { $0 is CameraAnnotation })
            view.addAnnotations(cameras.map { CameraAnnotation(coordinate: $0.coordinate) })
        }

        func apply(vehicle location: CLLocation?, to view: MKMapView) {
            guard let location else {
                guard let vehicle else { return }
                self.vehicle = nil
                followScale = 1
                view.removeAnnotation(vehicle)
                view.showsUserLocation = true
                view.setUserTrackingMode(appliedTracking.mapKitMode, animated: true)
                return
            }
            if let vehicle {
                guard location !== vehicle.location,
                      Date.now.timeIntervalSince(lastVehicleUpdate) >= detail.updateInterval else { return }
                lastVehicleUpdate = .now
                UIView.animate(
                    withDuration: detail == .full ? 0.9 : 0,
                    delay: 0,
                    options: [.curveLinear, .beginFromCurrentState, .allowUserInteraction]
                ) {
                    vehicle.update(location)
                    if self.isFollowingVehicle { view.camera = self.vehicleCamera(vehicle) }
                    self.rotateVehicle(on: view)
                }
            } else {
                let annotation = VehicleAnnotation(location)
                vehicle = annotation
                trackingToRestore = nil
                view.showsUserLocation = false
                view.addAnnotation(annotation)
                if isFollowingVehicle { followVehicle(on: view) }
            }
        }

        func followVehicle(on view: MKMapView) {
            guard isFollowingVehicle, let vehicle else { return }
            view.setCamera(vehicleCamera(vehicle), animated: true)
        }

        private func vehicleCamera(_ vehicle: VehicleAnnotation) -> MKMapCamera {
            let distanceToTurn = arrowCoordinate.map { vehicle.coordinate.distance(to: $0) }
            return MKMapCamera(
                lookingAtCenter: vehicle.coordinate,
                fromDistance: (appliedDimension == .tilted ? 700 : 1200) * followScale * DrivingZoom.scale(
                    speed: vehicle.location.speed,
                    distanceToTurn: distanceToTurn
                ),
                pitch: appliedDimension == .tilted ? DrivingZoom.pitch(distanceToTurn: distanceToTurn) : 0,
                heading: appliedTracking == .heading ? vehicle.course : 0
            )
        }

        private func rotateVehicle(on view: MKMapView) {
            guard let vehicle else { return }
            let angle = (vehicle.course - view.camera.heading) * .pi / 180
            view.view(for: vehicle)?.transform = CGAffineTransform(rotationAngle: angle)
        }

        func perform(_ command: MapModel.CameraCommand, on view: MKMapView) {
            switch command {
            case .zoom(let factor):
                if isFollowingVehicle {
                    followScale = min(max(followScale * factor, 0.5), 8)
                    followVehicle(on: view)
                } else if let camera = view.camera.copy() as? MKMapCamera {
                    camera.centerCoordinateDistance *= factor
                    view.setCamera(camera, animated: true)
                }
            case .drag(let offset):
                appliedTracking = .none
                trackingToRestore = nil
                model.tracking = .none
                view.setUserTrackingMode(.none, animated: false)
                guard let camera = view.camera.copy() as? MKMapCamera else { return }
                let center = view.convert(camera.centerCoordinate, toPointTo: view)
                camera.centerCoordinate = view.convert(
                    CGPoint(x: center.x - offset.width, y: center.y - offset.height),
                    toCoordinateFrom: view
                )
                view.setCamera(camera, animated: false)
            }
        }

        // MARK: 手勢
        // 跟隨車輛由我們控制視角，因此要自行偵測使用者接手地圖。

        func observeGestures(on view: MKMapView) {
            let recognizers = [
                UIPanGestureRecognizer(target: self, action: #selector(userMovedMap)),
                UIPinchGestureRecognizer(target: self, action: #selector(userMovedMap)),
                UIRotationGestureRecognizer(target: self, action: #selector(userMovedMap)),
            ]
            for recognizer in recognizers {
                recognizer.delegate = self
                view.addGestureRecognizer(recognizer)
            }
        }

        @objc private func userMovedMap(_ recognizer: UIGestureRecognizer) {
            guard recognizer.state == .began, isFollowingVehicle else { return }
            appliedTracking = .none
            model.tracking = .none
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }

        // MARK: 地圖 → 狀態
        // 這些回呼可能在 updateUIView 期間同步觸發，所以延後寫回 model。

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            guard vehicle == nil, trackingToRestore == nil else { return }
            let tracking = MapTracking(mode)
            guard tracking != appliedTracking else { return }
            appliedTracking = tracking
            Task { model.tracking = tracking }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            model.visibleRegion = mapView.region

            rotateVehicle(on: mapView)
            // 跟隨車輛時視角由我們決定，動畫中途的傾斜角不能當成使用者的選擇。
            guard !isFollowingVehicle else { return }

            let actual = MapDimension(pitch: mapView.camera.pitch)
            // 省電時的平面視角不是使用者選的，不寫回。
            if detail == .full, actual != appliedDimension {
                appliedDimension = actual
                Task { model.dimension = actual }
            }

            if let restore = trackingToRestore {
                trackingToRestore = nil
                mapView.setUserTrackingMode(restore.mapKitMode, animated: true)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            if let arrow = overlay as? ArrowLine {
                let renderer = MKMultiPolylineRenderer(multiPolyline: arrow)
                renderer.strokeColor = arrow.isCasing ? theme.palette.banner : .white
                renderer.lineWidth = arrow.isCasing ? 13 : 7
                renderer.lineCap = .round
                renderer.lineJoin = .round
                return renderer
            }
            guard let line = overlay as? RouteLine else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            switch line.style {
            case .casing:
                renderer.strokeColor = theme.palette.banner
                renderer.lineWidth = 13
            case .selected:
                renderer.strokeColor = theme.palette.route
                renderer.lineWidth = 9
            case .alternate:
                renderer.strokeColor = theme.palette.alternateRoute
                renderer.lineWidth = 6
            }
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            rotateVehicle(on: mapView)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is CameraAnnotation {
                let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.image = CameraSymbol.image
                view.displayPriority = .required
                view.isEnabled = false
                return view
            }
            if annotation is SignalAnnotation {
                let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.image = SignalSymbol.image
                // 縮小地圖時自動隱藏重疊的圖示。
                view.displayPriority = .defaultLow
                view.isEnabled = false
                return view
            }
            if annotation is VehicleAnnotation {
                let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.image = VehicleAnnotation.image(color: theme.palette.route)
                view.displayPriority = .required
                view.zPriority = .max
                view.isEnabled = false
                return view
            }
            guard annotation is PlaceAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.markerID, for: annotation)
            (view as? MKMarkerAnnotationView)?.markerTintColor = theme.palette.marker
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            guard let place = (annotation as? PlaceAnnotation)?.place, place != appliedSelection else { return }
            appliedSelection = place
            Task { model.selection = place }
        }

        func mapView(_ mapView: MKMapView, didDeselect annotation: MKAnnotation) {
            guard let place = (annotation as? PlaceAnnotation)?.place, place == appliedSelection else { return }
            appliedSelection = nil
            Task {
                // 點選另一個標記時，新的選取可能已經寫入。
                if model.selection == place { model.selection = nil }
            }
        }
    }
}

/// 車速快時拉遠看前方，接近轉彎時拉近看清楚路口。
enum DrivingZoom {
    static func scale(speed: Double, distanceToTurn: Double?) -> Double {
        // 時速約 45 公里起開始拉遠，約 110 公里時最遠。
        let extra = min(max((speed - 12.5) / 18, 0), 1) * 0.9
        return max(1 + extra * ease(distanceToTurn), turnFit(distanceToTurn))
    }

    /// 路口接近時，拉遠到轉彎箭頭落在橫幅下方，再隨距離縮短而放大。
    private static func turnFit(_ distance: Double?) -> Double {
        guard let distance else { return 1 }
        let fit = min(max((distance + 35) / 95, 1), 1.6)
        // 200 公尺外路口本來就在畫面外，逐漸回到一般比例。
        return 1 + (fit - 1) * min(max((400 - distance) / 200, 0), 1)
    }

    /// 傾斜越大，大樓越會擋住路線，而 MapKit 無法隱藏大樓；接近轉彎時改為近乎俯視。
    static func pitch(distanceToTurn: Double?) -> Double {
        25 + 20 * ease(distanceToTurn)
    }

    /// 500 公尺外為 1，到 150 公尺內漸變為 0。
    private static func ease(_ distance: Double?) -> Double {
        distance.map { min(max(($0 - 150) / 350, 0), 1) } ?? 1
    }
}

private final class RouteLine: MKPolyline {
    enum Style { case casing, selected, alternate }
    var style = Style.alternate
}

private final class ArrowLine: MKMultiPolyline {
    var isCasing = false
}

private final class VehicleAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    private(set) var location: CLLocation
    private(set) var course: Double

    init(_ location: CLLocation) {
        self.location = location
        coordinate = location.coordinate
        course = max(location.course, 0)
    }

    func update(_ location: CLLocation) {
        self.location = location
        coordinate = location.coordinate
        // 停車時方向無效，沿用上一個方向。
        if location.course >= 0 { course = location.course }
    }

    static func image(color: UIColor) -> UIImage {
        let size = CGSize(width: 44, height: 44)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
            color.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)).fill()
            let arrow = UIBezierPath()
            arrow.move(to: CGPoint(x: 22, y: 9))
            arrow.addLine(to: CGPoint(x: 32, y: 32))
            arrow.addLine(to: CGPoint(x: 22, y: 27))
            arrow.addLine(to: CGPoint(x: 12, y: 32))
            arrow.close()
            UIColor.white.setFill()
            arrow.fill()
        }
    }
}

private final class CameraAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

private final class SignalAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

private final class PlaceAnnotation: NSObject, MKAnnotation {
    let place: Place
    var coordinate: CLLocationCoordinate2D { place.coordinate }
    var title: String? { place.name }

    init(place: Place) {
        self.place = place
    }
}

private extension MapTracking {
    init(_ mode: MKUserTrackingMode) {
        switch mode {
        case .follow: self = .follow
        case .followWithHeading: self = .heading
        default: self = .none
        }
    }

    var mapKitMode: MKUserTrackingMode {
        switch self {
        case .none: .none
        case .follow: .follow
        case .heading: .followWithHeading
        }
    }
}
