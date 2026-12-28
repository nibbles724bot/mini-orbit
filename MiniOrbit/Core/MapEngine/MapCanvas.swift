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
        return view
    }

    func updateUIView(_ view: MKMapView, context: Context) {
        // 讓指南針與 MapKit 法律標示避開搜尋列及地點卡片。
        view.layoutMargins = UIEdgeInsets(top: 76, left: 16, bottom: selection == nil ? 8 : 130, right: 16)

        let coordinator = context.coordinator
        coordinator.apply(places: places, to: view)
        coordinator.apply(tracking: tracking, to: view)
        coordinator.apply(dimension: dimension, to: view)
        coordinator.apply(focus: focus, to: view)
        coordinator.apply(selection: selection, to: view)
    }

    @MainActor
    final class Coordinator: NSObject, MKMapViewDelegate {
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
            view.setUserTrackingMode(tracking.mapKitMode, animated: true)
        }

        func apply(dimension: MapDimension, to view: MKMapView) {
            guard dimension != appliedDimension else { return }
            appliedDimension = dimension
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
            if focus.places.count == 1, let place = focus.places.first {
                view.setCamera(
                    MKMapCamera(
                        lookingAtCenter: place.coordinate,
                        fromDistance: 1500,
                        pitch: appliedDimension.pitch,
                        heading: 0
                    ),
                    animated: true
                )
            } else {
                let rect = focus.places.reduce(MKMapRect.null) { rect, place in
                    rect.union(MKMapRect(origin: MKMapPoint(place.coordinate), size: MKMapSize(width: 1, height: 1)))
                }
                view.setVisibleMapRect(
                    rect,
                    edgePadding: UIEdgeInsets(top: 140, left: 60, bottom: 180, right: 90),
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

        // MARK: 地圖 → 狀態
        // 這些回呼可能在 updateUIView 期間同步觸發，所以延後寫回 model。

        func mapView(_ mapView: MKMapView, didChange mode: MKUserTrackingMode, animated: Bool) {
            guard trackingToRestore == nil else { return }
            let tracking = MapTracking(mode)
            guard tracking != appliedTracking else { return }
            appliedTracking = tracking
            Task { model.tracking = tracking }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            model.visibleRegion = mapView.region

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

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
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
