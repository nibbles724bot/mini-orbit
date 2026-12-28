import MapKit
import Observation

/// 地圖的單一狀態來源。介面只改這裡，由 MapCanvas 套用到 MKMapView。
@MainActor
@Observable
final class MapModel {
    struct FocusRequest: Equatable {
        let id = UUID()
        let coordinates: [CLLocationCoordinate2D]

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    }

    var dimension = MapDimension.flat
    var tracking = MapTracking.none
    var selection: Place?
    private(set) var places: [Place] = []
    private(set) var focus: FocusRequest?

    /// 目前可見範圍，搜尋時用來優先顯示附近結果。不驅動畫面更新。
    @ObservationIgnored var visibleRegion: MKCoordinateRegion?

    func show(_ newPlaces: [Place]) {
        places = newPlaces
        selection = newPlaces.count == 1 ? newPlaces.first : nil
        fit(newPlaces.map(\.coordinate))
    }

    func fit(_ coordinates: [CLLocationCoordinate2D]) {
        guard !coordinates.isEmpty else { return }
        tracking = .none
        focus = FocusRequest(coordinates: coordinates)
    }

    func clearPlaces() {
        places = []
        selection = nil
    }
}
