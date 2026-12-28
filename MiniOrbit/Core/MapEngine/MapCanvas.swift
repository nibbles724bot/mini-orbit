import MapKit
import SwiftUI

/// 用 MKMapView（而非 SwiftUI Map），因為 CarPlay 的 CPWindow 需要 UIKit 視圖，
/// Phase 3 可以沿用同一套視角控制。
struct MapCanvas: UIViewRepresentable {
    let model: MapModel
    // 以值傳入，讓 SwiftUI 在這些狀態改變時呼叫 updateUIView。
    let dimension: MapDimension
    let tracking: MapTracking
    let places: [Place]
    let selection: Place?
    let focus: MapModel.FocusRequest?
    let routes: [RoutePlan]
    let selectedRouteID: RoutePlan.ID?
    /// 導航中的車輛位置；nil 時顯示系統的使用者位置。
    let vehicle: CLLocation?

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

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
        return view
    }

    func updateUIView(_ view: MKMapView, context: Context) {
        // 讓指南針與 MapKit 法律標示避開搜尋列及地點卡片。
        view.layoutMargins = UIEdgeInsets(top: 76, left: 16, bottom: selection == nil ? 8 : 130, right: 16)

        let coordinator = context.coordinator
        coordinator.apply(places: places, to: view)
        coordinator.apply(routes: routes, selected: selectedRouteID, to: view)
        coordinator.apply(vehicle: vehicle, to: view)
        coordinator.apply(tracking: tracking, to: view)
        coordinator.apply(dimension: dimension, to: view)
        coordinator.apply(focus: focus, to: view)
        coordinator.apply(selection: selection, to: view)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        static let markerID = "place"

        private let model: MapModel
        // 記住已套用的值，避免重複套用而打斷使用者手勢。
        private var appliedDimension = MapDimension.flat
        private var appliedTracking = MapTracking.none
        private var appliedPlaces: [Place] = []
        private var appliedSelection: Place?
        private var appliedFocus: UUID?
        /// 改變傾斜角會讓 MapKit 中止跟隨，動畫結束後再恢復。
        private var trackingToRestore: MapTracking?
        private var appliedRoutes: [RoutePlan.ID] = []
        private var appliedRouteID: RoutePlan.ID?
        private var vehicle: VehicleAnnotation?

        private var isFollowingVehicle: Bool { vehicle != nil && appliedTracking != .none }

        init(model: MapModel) {
            self.model = model
        }

        // MARK: 狀態 → 地圖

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
                    edgePadding: UIEdgeInsets(top: 140, left: 60, bottom: 300, right: 90),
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
            // 選取的路線最後加入，才會疊在其他路線上面。
            let ordered = routes.filter { $0.id != selected } + routes.filter { $0.id == selected }
            for route in ordered {
                let coordinates = route.geometry.coordinates
                let line = RouteLine(coordinates: coordinates, count: coordinates.count)
                line.isSelected = route.id == selected
                view.addOverlay(line, level: .aboveRoads)
            }
        }

        func apply(vehicle location: CLLocation?, to view: MKMapView) {
            guard let location else {
                guard let vehicle else { return }
                self.vehicle = nil
                view.removeAnnotation(vehicle)
                view.showsUserLocation = true
                view.setUserTrackingMode(appliedTracking.mapKitMode, animated: true)
                return
            }
            if let vehicle {
                guard location !== vehicle.location else { return }
                UIView.animate(
                    withDuration: 0.9,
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

        private func followVehicle(on view: MKMapView) {
            guard isFollowingVehicle, let vehicle else { return }
            view.setCamera(vehicleCamera(vehicle), animated: true)
        }

        private func vehicleCamera(_ vehicle: VehicleAnnotation) -> MKMapCamera {
            MKMapCamera(
                lookingAtCenter: vehicle.coordinate,
                fromDistance: appliedDimension == .tilted ? 700 : 1200,
                pitch: appliedDimension.pitch,
                heading: appliedTracking == .heading ? vehicle.course : 0
            )
        }

        private func rotateVehicle(on view: MKMapView) {
            guard let vehicle else { return }
            let angle = (vehicle.course - view.camera.heading) * .pi / 180
            view.view(for: vehicle)?.transform = CGAffineTransform(rotationAngle: angle)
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
            if actual != appliedDimension {
                appliedDimension = actual
                Task { model.dimension = actual }
            }

            if let restore = trackingToRestore {
                trackingToRestore = nil
                mapView.setUserTrackingMode(restore.mapKitMode, animated: true)
            }
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? RouteLine else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKPolylineRenderer(polyline: line)
            renderer.strokeColor = line.isSelected ? Theme.route : Theme.alternateRoute
            renderer.lineWidth = line.isSelected ? 8 : 6
            renderer.lineCap = .round
            renderer.lineJoin = .round
            return renderer
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            rotateVehicle(on: mapView)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is VehicleAnnotation {
                let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
                view.image = VehicleAnnotation.image
                view.displayPriority = .required
                view.zPriority = .max
                view.isEnabled = false
                return view
            }
            guard annotation is PlaceAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.markerID, for: annotation)
            (view as? MKMarkerAnnotationView)?.markerTintColor = Theme.marker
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

private final class RouteLine: MKPolyline {
    var isSelected = false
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

    static let image: UIImage = {
        let size = CGSize(width: 44, height: 44)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
            Theme.route.setFill()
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
    }()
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
